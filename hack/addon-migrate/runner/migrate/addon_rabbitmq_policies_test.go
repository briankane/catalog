/*
Copyright 2026 The KubeVela Authors.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
*/

package migrate

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
	"github.com/google/cel-go/cel"
	"github.com/stretchr/testify/require"
	"k8s.io/apimachinery/pkg/util/version"
	celconfig "k8s.io/apiserver/pkg/apis/cel"
	"k8s.io/apiserver/pkg/cel/environment"
	"k8s.io/apiserver/pkg/cel/library"
)

// rmqPolicies evaluates the rabbitmq-operator addon's resources/policies.cue expression expr, as its template does.
func rmqPolicies(t *testing.T, expr string) []map[string]interface{} {
	t.Helper()
	src, err := os.ReadFile(filepath.Join(catalogRoot, "experimental", "addons", "rabbitmq-operator", "resources", "policies.cue"))
	require.NoError(t, err)
	ctx := cuecontext.New()
	file := ctx.CompileBytes(src)
	require.NoError(t, file.Err())
	v := ctx.CompileString(expr, cue.Scope(file))
	require.NoError(t, v.Err())
	var out []map[string]interface{}
	require.NoError(t, v.Decode(&out))
	return out
}

// rmqVAP is a ValidatingAdmissionPolicy's spec, as far as these tests read it.
type rmqVAP struct {
	ops         []string
	variables   [][2]string
	validations [][2]string
}

func rmqPolicyNamed(t *testing.T, objs []map[string]interface{}, name string) rmqVAP {
	t.Helper()
	for _, o := range objs {
		md := o["metadata"].(map[string]interface{})
		if o["kind"] != "ValidatingAdmissionPolicy" || md["name"] != name {
			continue
		}
		spec := o["spec"].(map[string]interface{})
		require.Equal(t, "Fail", spec["failurePolicy"], "policy %s must fail closed", name)
		p := rmqVAP{}
		for _, r := range spec["matchConstraints"].(map[string]interface{})["resourceRules"].([]interface{}) {
			for _, op := range r.(map[string]interface{})["operations"].([]interface{}) {
				p.ops = append(p.ops, op.(string))
			}
		}
		if vs, ok := spec["variables"].([]interface{}); ok {
			for _, v := range vs {
				m := v.(map[string]interface{})
				p.variables = append(p.variables, [2]string{m["name"].(string), m["expression"].(string)})
			}
		}
		for _, v := range spec["validations"].([]interface{}) {
			m := v.(map[string]interface{})
			p.validations = append(p.validations, [2]string{m["expression"].(string), m["messageExpression"].(string)})
		}
		return p
	}
	t.Fatalf("no ValidatingAdmissionPolicy %s", name)
	return rmqVAP{}
}

// rmqEnv is the API server's CEL environment for admission policies at Kubernetes 1.33, the addon's floor.
var rmqEnv = func() *cel.Env {
	set, err := environment.MustBaseEnvSet(version.MajorMinor(1, 33)).Extend(environment.VersionedOptions{
		IntroducedVersion: version.MajorMinor(1, 0),
		EnvOptions: []cel.EnvOption{
			cel.Variable("object", cel.DynType),
			cel.Variable("oldObject", cel.DynType),
			cel.Variable("params", cel.DynType),
			cel.Variable("variables", cel.MapType(cel.StringType, cel.DynType)),
		},
	})
	if err != nil {
		panic(err)
	}
	env, err := set.Env(environment.StoredExpressions)
	if err != nil {
		panic(err)
	}
	return env
}()

func rmqEval(expr string, act map[string]interface{}) (interface{}, error) {
	ast, iss := rmqEnv.Compile(expr)
	if iss.Err() != nil {
		return nil, fmt.Errorf("compile %q: %w", expr, iss.Err())
	}
	prg, err := rmqEnv.Program(ast, cel.CostLimit(celconfig.PerCallLimit), cel.CostTracking(&library.CostEstimator{}))
	if err != nil {
		return nil, err
	}
	out, _, err := prg.Eval(act)
	if err != nil {
		return nil, fmt.Errorf("eval %q: %w", expr, err)
	}
	return out.Value(), nil
}

// admit runs a policy as the API server does: unmatched operations pass; otherwise each validation in turn, refusing
// with the first that fails. An expression that errors is the test's failure, not a refusal.
func (p rmqVAP) admit(op string, object, oldObject, params map[string]interface{}) (bool, string, error) {
	matched := false
	for _, o := range p.ops {
		matched = matched || o == op
	}
	if !matched {
		return true, "", nil
	}
	orNil := func(m map[string]interface{}) interface{} {
		if m == nil {
			return nil
		}
		return m
	}
	vars := map[string]interface{}{}
	act := map[string]interface{}{"object": orNil(object), "oldObject": orNil(oldObject), "params": orNil(params), "variables": vars}
	for _, v := range p.variables {
		out, err := rmqEval(v[1], act)
		if err != nil {
			return false, "", fmt.Errorf("variable %s: %w", v[0], err)
		}
		vars[v[0]] = out
	}
	for _, v := range p.validations {
		out, err := rmqEval(v[0], act)
		if err != nil {
			return false, "", err
		}
		if ok, isBool := out.(bool); !isBool {
			return false, "", fmt.Errorf("%q is %T, not a bool", v[0], out)
		} else if ok {
			continue
		}
		msg, err := rmqEval(v[1], act)
		if err != nil {
			return false, "", fmt.Errorf("message: %w", err)
		}
		return false, msg.(string), nil
	}
	return true, "", nil
}

// rmqObj is a RabbitmqCluster in rabbitmq, with the image and replicas given (empty and -1 leave them out) and labels.
func rmqObj(image string, replicas int64, labels map[string]interface{}) map[string]interface{} {
	spec := map[string]interface{}{}
	if image != "" {
		spec["image"] = image
	}
	if replicas >= 0 {
		spec["replicas"] = replicas
	}
	if labels == nil {
		labels = map[string]interface{}{}
	}
	return map[string]interface{}{
		"apiVersion": "rabbitmq.com/v1beta1", "kind": "RabbitmqCluster",
		"metadata": map[string]interface{}{"name": "events", "namespace": "rabbitmq", "labels": labels},
		"spec":     spec,
	}
}

func TestRabbitmqDeletionProtection(t *testing.T) {
	p := rmqPolicyNamed(t, rmqPolicies(t, "#Policies.out"), "rabbitmq-deletion-protection")
	protected := map[string]interface{}{"rabbitmq.oam.dev/deletion-protection": "true"}

	ok, msg, err := p.admit("DELETE", nil, rmqObj("", -1, protected), nil)
	require.NoError(t, err)
	require.False(t, ok)
	require.Equal(t, "RabbitmqCluster rabbitmq/events is protected from deletion, as deleting it deletes its volumes and every message on them. "+
		"Set deletionProtection=false on its cluster component and apply that on its own, then delete it", msg)

	for name, labels := range map[string]map[string]interface{}{
		"labelled false":    {"rabbitmq.oam.dev/deletion-protection": "false"},
		"not labelled":      nil,
		"other labels only": {"app": "events"},
	} {
		ok, _, err := p.admit("DELETE", nil, rmqObj("", -1, labels), nil)
		require.NoError(t, err, name)
		require.True(t, ok, name)
	}
	ok, _, err = p.admit("UPDATE", rmqObj("", -1, protected), rmqObj("", -1, protected), nil)
	require.NoError(t, err)
	require.True(t, ok, "an update isn't a delete")
}

func TestRabbitmqScaleSafety(t *testing.T) {
	p := rmqPolicyNamed(t, rmqPolicies(t, "#Policies.out"), "rabbitmq-scale-safety")
	for _, c := range []struct {
		from, to int64
		ok       bool
	}{
		{3, 5, true}, {3, 3, true}, {1, 3, true}, {5, 3, false}, {3, 1, false}, {3, 0, true}, {0, 3, true},
		// -1 stands for unset: the CRD's default, 1.
		{-1, 3, true}, {-1, 1, true}, {3, -1, false},
	} {
		ok, msg, err := p.admit("UPDATE", rmqObj("", c.to, nil), rmqObj("", c.from, nil), nil)
		require.NoError(t, err)
		require.Equal(t, c.ok, ok, "%d to %d: %s", c.from, c.to, msg)
	}
	_, msg, err := p.admit("UPDATE", rmqObj("", 3, nil), rmqObj("", 5, nil), nil)
	require.NoError(t, err)
	require.Equal(t, "RabbitmqCluster rabbitmq/events would go from 5 to 3 replicas: the operator scales RabbitMQ up only, as a node leaving takes its share of quorum queues and streams with it. "+
		"Scale to 0 and back, or move the queues to a new, smaller cluster", msg)
	_, msg, err = p.admit("UPDATE", rmqObj("", -1, nil), rmqObj("", 3, nil), nil)
	require.NoError(t, err)
	require.Contains(t, msg, "would go from 3 to 1 replicas", "an unset replicas reads as 1")
}

func TestRabbitmqVersionSkew(t *testing.T) {
	p := rmqPolicyNamed(t, rmqPolicies(t, "#Policies.out"), "rabbitmq-version-skew")
	for _, c := range []struct {
		from, to string
		ok       bool
		msg      string
	}{
		{"rabbitmq:4.3.9-management", "rabbitmq:4.4.2-management", true, ""},
		{"rabbitmq:4.4.1-management", "rabbitmq:4.4.2-management", true, ""},
		{"rabbitmq:4.4.2-management", "rabbitmq:4.4.1-management", true, ""},
		{"docker.io/bitnami/rabbitmq:3.13.7-debian-12-r0", "rabbitmq:4.0.9-management", true, ""},
		{"rabbitmq:4.2.4-management", "rabbitmq:4.4.2-management", false, "would move RabbitMQ from 4.2 to 4.4: RabbitMQ moves up one minor at a time, with every feature flag enabled before the next"},
		{"rabbitmq:4.4.2-management", "rabbitmq:4.3.9-management", false, "would move RabbitMQ from 4.4 to 4.3: RabbitMQ never moves back, as an older version cannot read what a newer one wrote"},
		{"bitnami/rabbitmq:3.10.14-debian-11-r1", "rabbitmq:4.4.2-management", false, "from 3.10 to 4.4"},
		{"rabbitmq:3.12.0", "rabbitmq:4.0.0", false, "from 3.12 to 4.0"},
		{"registry.example.com:5000/mirror/rabbitmq:4.3.9-management", "registry.example.com:5000/mirror/rabbitmq:4.4.2-management", true, ""},
		{"registry.example.com:5000/mirror/rabbitmq:4.4.2", "registry.example.com:5000/mirror/rabbitmq:4.2.4", false, "from 4.4 to 4.2"},
		// What the policy can't read, it lets through: 1.x left image empty, and a digest says nothing.
		{"", "rabbitmq:4.4.2-management", true, ""},
		{"rabbitmq@sha256:abc", "rabbitmq:4.4.2-management", true, ""},
		{"rabbitmq:4.4.2-management", "", true, ""},
		{"rabbitmq:latest", "rabbitmq:4.4.2-management", true, ""},
	} {
		ok, msg, err := p.admit("UPDATE", rmqObj(c.to, 1, nil), rmqObj(c.from, 1, nil), nil)
		require.NoError(t, err, "%s to %s", c.from, c.to)
		require.Equal(t, c.ok, ok, "%s to %s: %s", c.from, c.to, msg)
		if c.msg != "" {
			require.Contains(t, msg, c.msg)
			require.Contains(t, msg, "RabbitmqCluster rabbitmq/events ")
		}
	}
}

func TestRabbitmqInUse(t *testing.T) {
	objs := rmqPolicies(t, `(#InUse & {marker: "rabbitmq-in-use", namespace: "rabbitmq-system", namespaces: ["rabbitmq", "orders"]}).out`)
	p := rmqPolicyNamed(t, objs, "rabbitmq-in-use-rabbitmqclusters")
	require.Equal(t, []string{"DELETE"}, p.ops)
	ok, msg, err := p.admit("DELETE", nil, map[string]interface{}{"metadata": map[string]interface{}{"name": "rabbitmq-in-use"}}, rmqObj("", -1, nil))
	require.NoError(t, err)
	require.False(t, ok)
	require.Equal(t, "RabbitmqCluster rabbitmq/events exists: the rabbitmq-operator addon runs the operator that manages it. Delete the RabbitMQ clusters first, after moving what they hold, then disable again", msg)

	bindings := []string{}
	for _, o := range objs {
		if o["kind"] != "ValidatingAdmissionPolicyBinding" {
			continue
		}
		spec := o["spec"].(map[string]interface{})
		ref := spec["paramRef"].(map[string]interface{})
		require.Equal(t, "Allow", ref["parameterNotFoundAction"], "no cluster in a namespace lets the delete through")
		require.Equal(t, []interface{}{"Deny"}, spec["validationActions"])
		bindings = append(bindings, ref["namespace"].(string))
	}
	require.Equal(t, []string{"rabbitmq", "orders"}, bindings)
}
