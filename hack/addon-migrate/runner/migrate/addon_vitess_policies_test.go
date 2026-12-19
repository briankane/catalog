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

// vitessPolicies evaluates the vitess addon's resources/policies.cue expression expr, as its template does.
func vitessPolicies(t *testing.T, expr string) []map[string]interface{} {
	t.Helper()
	src, err := os.ReadFile(filepath.Join(catalogRoot, "experimental", "addons", "vitess", "resources", "policies.cue"))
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

// vap is a ValidatingAdmissionPolicy's spec, as far as these tests read it.
type vap struct {
	ops         []string
	variables   [][2]string
	validations [][2]string
}

func policyNamed(t *testing.T, objs []map[string]interface{}, name string) vap {
	t.Helper()
	for _, o := range objs {
		md := o["metadata"].(map[string]interface{})
		if o["kind"] != "ValidatingAdmissionPolicy" || md["name"] != name {
			continue
		}
		spec := o["spec"].(map[string]interface{})
		require.Equal(t, "Fail", spec["failurePolicy"], "policy %s must fail closed", name)
		p := vap{}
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
	return vap{}
}

var vapEnv = func() *cel.Env {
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

// maxCost is the highest runtime cost any expression has reached, against the API server's limit per expression.
var maxCost uint64

func evalCEL(expr string, act map[string]interface{}) (interface{}, error) {
	ast, iss := vapEnv.Compile(expr)
	if iss.Err() != nil {
		return nil, fmt.Errorf("compile %q: %w", expr, iss.Err())
	}
	prg, err := vapEnv.Program(ast, cel.CostLimit(celconfig.PerCallLimit), cel.CostTracking(&library.CostEstimator{}))
	if err != nil {
		return nil, err
	}
	out, det, err := prg.Eval(act)
	if det != nil && det.ActualCost() != nil && *det.ActualCost() > maxCost {
		maxCost = *det.ActualCost()
	}
	if err != nil {
		return nil, fmt.Errorf("eval %q: %w", expr, err)
	}
	return out.Value(), nil
}

// admit runs a policy as the API server does: unmatched operations pass; otherwise each validation in turn, refusing
// with the first that fails. An expression that errors is the test's failure, not a refusal.
func (p vap) admit(op string, object, oldObject, params map[string]interface{}) (bool, string, error) {
	matched := false
	for _, o := range p.ops {
		matched = matched || o == op
	}
	if !matched {
		return true, "", nil
	}
	vars := map[string]interface{}{}
	act := map[string]interface{}{"object": nilIfEmpty(object), "oldObject": nilIfEmpty(oldObject), "params": nilIfEmpty(params), "variables": vars}
	for _, v := range p.variables {
		out, err := evalCEL(v[1], act)
		if err != nil {
			return false, "", fmt.Errorf("variable %s: %w", v[0], err)
		}
		vars[v[0]] = out
	}
	for _, v := range p.validations {
		out, err := evalCEL(v[0], act)
		if err != nil {
			return false, "", err
		}
		if ok, isBool := out.(bool); !isBool {
			return false, "", fmt.Errorf("%q is %T, not a bool", v[0], out)
		} else if ok {
			continue
		}
		msg, err := evalCEL(v[1], act)
		if err != nil {
			return false, "", fmt.Errorf("message: %w", err)
		}
		return false, msg.(string), nil
	}
	return true, "", nil
}

func nilIfEmpty(m map[string]interface{}) interface{} {
	if m == nil {
		return nil
	}
	return m
}

// cluster is a VitessCluster as the cluster component renders one, with keyspaces of one equal partitioning each.
func cluster(name string, keyspaces map[string]int, image, mysqld string) map[string]interface{} {
	ks := []interface{}{}
	for n, parts := range keyspaces {
		ks = append(ks, map[string]interface{}{"name": n, "partitionings": []interface{}{map[string]interface{}{"equal": map[string]interface{}{"parts": int64(parts)}}}})
	}
	images := map[string]interface{}{}
	if image != "" {
		for _, c := range []string{"vtctld", "vtgate", "vttablet", "vtbackup", "vtorc"} {
			images[c] = image
		}
	}
	if mysqld != "" {
		images["mysqld"] = map[string]interface{}{"mysql80Compatible": mysqld}
	}
	return map[string]interface{}{
		"apiVersion": "planetscale.com/v2", "kind": "VitessCluster",
		"metadata": map[string]interface{}{"name": name, "namespace": "vitess", "labels": map[string]interface{}{}, "annotations": map[string]interface{}{}},
		"spec":     map[string]interface{}{"keyspaces": ks, "images": images},
	}
}

func withMeta(o map[string]interface{}, key, field, value string) map[string]interface{} {
	o["metadata"].(map[string]interface{})[field].(map[string]interface{})[key] = value
	return o
}

const (
	v24   = "vitess/lite:v24.0.6"
	v23   = "vitess/lite:v23.0.9"
	my84  = "vitess/lite:v24.0.6-mysql84"
	my80  = "vitess/lite:v24.0.6-mysql80"
	my80b = "vitess/lite:v23.0.9-mysql80"
)

func TestVitessDeletionProtection(t *testing.T) {
	p := policyNamed(t, vitessPolicies(t, "(#Policies & {vitess: 24}).out"), "vitess-deletion-protection")

	t.Run("refuses deleting a protected cluster, saying how to turn it off", func(t *testing.T) {
		ok, msg, err := p.admit("DELETE", nil, withMeta(cluster("orders", nil, v24, ""), "vitess.oam.dev/deletion-protection", "labels", "true"), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "VitessCluster vitess/orders is protected from deletion, as deleting it deletes every tablet volume and the data on it. "+
			"Set deletionProtection=false on its cluster component and apply that on its own, then delete it", msg)
	})

	t.Run("lets an unprotected cluster go", func(t *testing.T) {
		ok, _, err := p.admit("DELETE", nil, withMeta(cluster("orders", nil, v24, ""), "vitess.oam.dev/deletion-protection", "labels", "false"), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("lets a hand-made cluster with no labels go", func(t *testing.T) {
		c := cluster("orders", nil, v24, "")
		delete(c["metadata"].(map[string]interface{}), "labels")
		ok, _, err := p.admit("DELETE", nil, c, nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("updates are no concern of it, so turning protection off is an update like any other", func(t *testing.T) {
		old := withMeta(cluster("orders", nil, v24, ""), "vitess.oam.dev/deletion-protection", "labels", "true")
		ok, _, err := p.admit("UPDATE", withMeta(cluster("orders", nil, v24, ""), "vitess.oam.dev/deletion-protection", "labels", "false"), old, nil)
		require.NoError(t, err)
		require.True(t, ok)
	})
}

func TestVitessPartitionSafety(t *testing.T) {
	p := policyNamed(t, vitessPolicies(t, "(#Policies & {vitess: 24}).out"), "vitess-partition-safety")

	t.Run("refuses changing a keyspace's shards in place, naming it and the way round", func(t *testing.T) {
		ok, msg, err := p.admit("UPDATE", cluster("orders", map[string]int{"customer": 2}, v24, ""), cluster("orders", map[string]int{"customer": 1}, v24, ""), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "VitessCluster vitess/orders: keyspace customer would change its partitioning in place, which drops the data on its shards. "+
			"Add the new partitioning beside the old one (reshardTo), move the data with the vreplication step, then drop the old one", msg)
	})

	reshard := func(parts ...int) map[string]interface{} {
		c := cluster("orders", map[string]int{"customer": parts[0]}, v24, "")
		ps := []interface{}{}
		for _, n := range parts {
			ps = append(ps, map[string]interface{}{"equal": map[string]interface{}{"parts": int64(n)}})
		}
		c["spec"].(map[string]interface{})["keyspaces"].([]interface{})[0].(map[string]interface{})["partitionings"] = ps
		return c
	}

	t.Run("allows adding a second partitioning beside the first, then dropping the first", func(t *testing.T) {
		ok, _, err := p.admit("UPDATE", reshard(1, 2), reshard(1), nil)
		require.NoError(t, err)
		require.True(t, ok)
		ok, _, err = p.admit("UPDATE", reshard(2), reshard(1, 2), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("refuses a hex width changed in place", func(t *testing.T) {
		wide := reshard(2)
		wide["spec"].(map[string]interface{})["keyspaces"].([]interface{})[0].(map[string]interface{})["partitionings"].([]interface{})[0].(map[string]interface{})["equal"].(map[string]interface{})["hexWidth"] = int64(4)
		ok, _, err := p.admit("UPDATE", wide, reshard(2), nil)
		require.NoError(t, err)
		require.False(t, ok)
	})

	t.Run("refuses custom shards whose key ranges change", func(t *testing.T) {
		custom := func(ends ...string) map[string]interface{} {
			c := reshard(1)
			shards := []interface{}{}
			start := ""
			for _, e := range ends {
				shards = append(shards, map[string]interface{}{"keyRange": map[string]interface{}{"start": start, "end": e}})
				start = e
			}
			c["spec"].(map[string]interface{})["keyspaces"].([]interface{})[0].(map[string]interface{})["partitionings"] = []interface{}{map[string]interface{}{"custom": map[string]interface{}{"shards": shards}}}
			return c
		}
		ok, _, err := p.admit("UPDATE", custom("40", ""), custom("80", ""), nil)
		require.NoError(t, err)
		require.False(t, ok)
		ok, _, err = p.admit("UPDATE", custom("80", ""), custom("80", ""), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("a new keyspace, a removed one and unchanged ones are no concern", func(t *testing.T) {
		ok, _, err := p.admit("UPDATE", cluster("orders", map[string]int{"commerce": 1, "customer": 2}, v24, ""), cluster("orders", map[string]int{"commerce": 1, "lookup": 1}, v24, ""), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("a create is no concern", func(t *testing.T) {
		ok, _, err := p.admit("CREATE", cluster("orders", map[string]int{"customer": 2}, v24, ""), nil, nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("stays well inside the API server's cost limit with 200 keyspaces", func(t *testing.T) {
		many := map[string]int{}
		for i := 0; i < 200; i++ {
			many[fmt.Sprintf("ks%03d", i)] = 2
		}
		maxCost = 0
		ok, _, err := p.admit("UPDATE", cluster("orders", many, v24, ""), cluster("orders", many, v24, ""), nil)
		require.NoError(t, err)
		require.True(t, ok)
		require.Less(t, maxCost, uint64(celconfig.PerCallLimit/2), "cost %d", maxCost)
		t.Logf("partition safety over 200 keyspaces: cost %d of %d", maxCost, celconfig.PerCallLimit)
	})
}

func TestVitessVersionSkew(t *testing.T) {
	p := policyNamed(t, vitessPolicies(t, "(#Policies & {vitess: 24}).out"), "vitess-version-skew")

	t.Run("a cluster on 24 or 23 under the operator for 24", func(t *testing.T) {
		for _, img := range []string{v24, v23, "registry.example.com:5000/vitess/lite:v24.0.6@sha256:abc"} {
			ok, msg, err := p.admit("CREATE", cluster("orders", nil, img, my84), nil, nil)
			require.NoError(t, err)
			require.True(t, ok, "%s: %s", img, msg)
		}
	})

	t.Run("refuses a major the operator doesn't run", func(t *testing.T) {
		ok, msg, err := p.admit("CREATE", cluster("orders", nil, "vitess/lite:v25.0.0", ""), nil, nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "VitessCluster vitess/orders asks for Vitess 25, but the vitess addon runs an operator for Vitess 24 and 23 only", msg)
		ok, _, err = p.admit("CREATE", cluster("orders", nil, "vitess/lite:v22.0.4", ""), nil, nil)
		require.NoError(t, err)
		require.False(t, ok)
	})

	t.Run("under the operator for 23, refuses 24", func(t *testing.T) {
		p23 := policyNamed(t, vitessPolicies(t, "(#Policies & {vitess: 23}).out"), "vitess-version-skew")
		ok, msg, err := p23.admit("CREATE", cluster("orders", nil, v24, ""), nil, nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Contains(t, msg, "asks for Vitess 24, but the vitess addon runs an operator for Vitess 23 and 22 only")
	})

	t.Run("with no operator of the addon's, pairs nothing but still keeps the moves in order", func(t *testing.T) {
		p0 := policyNamed(t, vitessPolicies(t, "(#Policies & {vitess: 0}).out"), "vitess-version-skew")
		ok, _, err := p0.admit("CREATE", cluster("orders", nil, "vitess/lite:v25.0.0", ""), nil, nil)
		require.NoError(t, err)
		require.True(t, ok)
		ok, _, err = p0.admit("UPDATE", cluster("orders", nil, v23, ""), cluster("orders", nil, v24, ""), nil)
		require.NoError(t, err)
		require.False(t, ok)
	})

	t.Run("moves up one major", func(t *testing.T) {
		ok, _, err := p.admit("UPDATE", cluster("orders", nil, v24, ""), cluster("orders", nil, v23, ""), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("refuses going back, naming both majors", func(t *testing.T) {
		ok, msg, err := p.admit("UPDATE", cluster("orders", nil, v23, ""), cluster("orders", nil, v24, ""), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "VitessCluster vitess/orders would move Vitess from 24 to 23: Vitess moves up one major at a time, and never back", msg)
	})

	t.Run("refuses a skipped major", func(t *testing.T) {
		p25 := policyNamed(t, vitessPolicies(t, "(#Policies & {vitess: 0}).out"), "vitess-version-skew")
		ok, msg, err := p25.admit("UPDATE", cluster("orders", nil, v24, ""), cluster("orders", nil, "vitess/lite:v22.0.4", ""), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Contains(t, msg, "would move Vitess from 22 to 24")
	})

	t.Run("ignores images with no version tag, such as latest", func(t *testing.T) {
		ok, _, err := p.admit("UPDATE", cluster("orders", nil, "vitess/lite:latest", ""), cluster("orders", nil, v23, ""), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("refuses MySQL 8.0 to 8.4 until the cluster was prepared in an earlier update", func(t *testing.T) {
		ok, msg, err := p.admit("UPDATE", cluster("orders", nil, v24, my84), cluster("orders", nil, v24, my80), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "VitessCluster vitess/orders would move MySQL from 8.0 to 8.4 before it is prepared: set prepareMySQL84 on its cluster component and apply that on its own, "+
			"wait for every tablet to restart, then set mysql to 8.4", msg)

		// Prepared in the same update is not prepared: the tablets haven't restarted with it.
		ok, _, err = p.admit("UPDATE", withMeta(cluster("orders", nil, v24, my84), "vitess.oam.dev/mysql-84-prepared", "annotations", "true"), cluster("orders", nil, v24, my80), nil)
		require.NoError(t, err)
		require.False(t, ok)

		ok, _, err = p.admit("UPDATE", cluster("orders", nil, v24, my84), withMeta(cluster("orders", nil, v24, my80), "vitess.oam.dev/mysql-84-prepared", "annotations", "true"), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("MySQL 8.0 moving with Vitess is still 8.0", func(t *testing.T) {
		ok, _, err := p.admit("UPDATE", cluster("orders", nil, v24, my80), cluster("orders", nil, v23, my80b), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("refuses MySQL 8.4 back to 8.0", func(t *testing.T) {
		ok, msg, err := p.admit("UPDATE", cluster("orders", nil, v24, my80), cluster("orders", nil, v24, my84), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Contains(t, msg, "would move MySQL from 8.4 back to 8.0")
	})
}

func TestVitessInUse(t *testing.T) {
	objs := vitessPolicies(t, `(#InUse & {marker: "vitess-in-use", namespace: "vitess-system", namespaces: ["vitess", "payments"]}).out`)

	t.Run("one policy per kind, failing closed, over the marker's deletion alone", func(t *testing.T) {
		for _, k := range []string{"vitessclusters", "etcdlockservers"} {
			p := policyNamed(t, objs, "vitess-in-use-"+k)
			require.Equal(t, []string{"DELETE"}, p.ops)
		}
	})

	t.Run("refuses once per object found, naming it", func(t *testing.T) {
		p := policyNamed(t, objs, "vitess-in-use-vitessclusters")
		ok, msg, err := p.admit("DELETE", nil, nil, cluster("orders", nil, "", ""))
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "VitessCluster vitess/orders exists: the vitess addon runs the operator that manages it. Delete the Vitess clusters first, then disable again", msg)
	})

	t.Run("a binding per namespace and kind, reading that namespace, for the marker's namespace", func(t *testing.T) {
		var bindings []string
		for _, o := range objs {
			if o["kind"] != "ValidatingAdmissionPolicyBinding" {
				continue
			}
			spec := o["spec"].(map[string]interface{})
			ref := spec["paramRef"].(map[string]interface{})
			require.Equal(t, "Allow", ref["parameterNotFoundAction"])
			require.Equal(t, map[string]interface{}{"namespaceSelector": map[string]interface{}{"matchLabels": map[string]interface{}{"kubernetes.io/metadata.name": "vitess-system"}}}, spec["matchResources"])
			bindings = append(bindings, fmt.Sprintf("%s:%s", spec["policyName"], ref["namespace"]))
		}
		require.ElementsMatch(t, []string{
			"vitess-in-use-vitessclusters:vitess", "vitess-in-use-vitessclusters:payments",
			"vitess-in-use-etcdlockservers:vitess", "vitess-in-use-etcdlockservers:payments",
		}, bindings)
	})
}
