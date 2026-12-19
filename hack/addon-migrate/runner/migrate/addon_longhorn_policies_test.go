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

// longhornPolicies renders the in-use policies of the longhorn addon's resources/in-use.cue, with what the rest of the
// addon gives that file beside it.
func longhornPolicies(t *testing.T) []map[string]interface{} {
	t.Helper()
	src, err := os.ReadFile(filepath.Join(catalogRoot, "experimental", "addons", "longhorn", "resources", "in-use.cue"))
	require.NoError(t, err)
	file := string(src) + `
_namespace: "longhorn-system"
_install: components: [{name: "longhorn"}]
parameter: {chartInstall: true, allowUninstall: false}
policies: [for p in _policies for o in p.objects {o}]
`
	v := cuecontext.New().CompileString(file)
	require.NoError(t, v.Err())
	var out []map[string]interface{}
	require.NoError(t, v.LookupPath(cue.ParsePath("policies")).Decode(&out))
	return out
}

// longhornVAP is a ValidatingAdmissionPolicy and its binding, as far as these tests read them.
type longhornVAP struct {
	ops, names  []string
	paramKind   string
	validations [][2]string
}

func longhornPolicy(t *testing.T, objs []map[string]interface{}, name string) longhornVAP {
	t.Helper()
	p := longhornVAP{}
	found, bound := false, false
	for _, o := range objs {
		if o["metadata"].(map[string]interface{})["name"] != name {
			continue
		}
		spec := o["spec"].(map[string]interface{})
		switch o["kind"] {
		case "ValidatingAdmissionPolicy":
			found = true
			require.Equal(t, "Fail", spec["failurePolicy"], "policy %s must fail closed", name)
			if pk, ok := spec["paramKind"].(map[string]interface{}); ok {
				p.paramKind = pk["kind"].(string)
			}
			for _, r := range spec["matchConstraints"].(map[string]interface{})["resourceRules"].([]interface{}) {
				rule := r.(map[string]interface{})
				require.Equal(t, []interface{}{"configmaps"}, rule["resources"])
				for _, op := range rule["operations"].([]interface{}) {
					p.ops = append(p.ops, op.(string))
				}
				for _, n := range rule["resourceNames"].([]interface{}) {
					p.names = append(p.names, n.(string))
				}
			}
			for _, v := range spec["validations"].([]interface{}) {
				m := v.(map[string]interface{})
				p.validations = append(p.validations, [2]string{m["expression"].(string), m["messageExpression"].(string)})
			}
		case "ValidatingAdmissionPolicyBinding":
			bound = true
			require.Equal(t, name, spec["policyName"])
			require.Equal(t, []interface{}{"Deny"}, spec["validationActions"])
			sel := spec["matchResources"].(map[string]interface{})["namespaceSelector"].(map[string]interface{})["matchLabels"]
			require.Equal(t, map[string]interface{}{"kubernetes.io/metadata.name": "longhorn-system"}, sel)
			if pr, ok := spec["paramRef"].(map[string]interface{}); ok {
				require.Equal(t, "Allow", pr["parameterNotFoundAction"], "a missing param must let the delete through")
			}
		}
	}
	require.True(t, found, "no ValidatingAdmissionPolicy %s", name)
	require.True(t, bound, "no ValidatingAdmissionPolicyBinding %s", name)
	return p
}

var longhornCELEnv = func() *cel.Env {
	set, err := environment.MustBaseEnvSet(version.MajorMinor(1, 33)).Extend(environment.VersionedOptions{
		IntroducedVersion: version.MajorMinor(1, 0),
		EnvOptions: []cel.EnvOption{
			cel.Variable("object", cel.DynType),
			cel.Variable("oldObject", cel.DynType),
			cel.Variable("params", cel.DynType),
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

func longhornEval(expr string, act map[string]interface{}) (interface{}, error) {
	ast, iss := longhornCELEnv.Compile(expr)
	if iss.Err() != nil {
		return nil, fmt.Errorf("compile %q: %w", expr, iss.Err())
	}
	prg, err := longhornCELEnv.Program(ast, cel.CostLimit(celconfig.PerCallLimit), cel.CostTracking(&library.CostEstimator{}))
	if err != nil {
		return nil, err
	}
	out, _, err := prg.Eval(act)
	if err != nil {
		return nil, fmt.Errorf("eval %q: %w", expr, err)
	}
	return out.Value(), nil
}

// admit runs the policy as the API server runs it on deleting the ConfigMap name, once per param (or once with none
// when the policy takes no params, or none exist: parameterNotFoundAction Allow), refusing with the first validation
// that fails. An expression that errors is the test's failure, not a refusal.
func (p longhornVAP) admit(name string, old map[string]interface{}, params ...map[string]interface{}) (bool, string, error) {
	matched := false
	for _, op := range p.ops {
		matched = matched || op == "DELETE"
	}
	named := false
	for _, n := range p.names {
		named = named || n == name
	}
	if !matched || !named {
		return true, "", nil
	}
	if p.paramKind != "" && len(params) == 0 {
		return true, "", nil
	}
	if p.paramKind == "" {
		params = []map[string]interface{}{nil}
	}
	for _, param := range params {
		act := map[string]interface{}{"object": nil, "oldObject": old, "params": param}
		for _, v := range p.validations {
			out, err := longhornEval(v[0], act)
			if err != nil {
				return false, "", err
			}
			if out == true {
				continue
			}
			msg, err := longhornEval(v[1], act)
			if err != nil {
				return false, "", fmt.Errorf("message: %w", err)
			}
			return false, msg.(string), nil
		}
	}
	return true, "", nil
}

func longhornMarker(allowUninstall string) map[string]interface{} {
	data := map[string]interface{}{"reason": "x"}
	if allowUninstall != "" {
		data["allowUninstall"] = allowUninstall
	}
	return map[string]interface{}{"kind": "ConfigMap", "metadata": map[string]interface{}{"name": "longhorn-in-use", "namespace": "longhorn-system"}, "data": data}
}

const longhornWhy = "the longhorn addon would uninstall Longhorn, which deletes every Longhorn volume and its data. " +
	"Delete the claims on Longhorn and wait for their volumes to go, then disable again"

// TestLonghornInUsePolicies runs the policies over deleting the marker ConfigMap, which the addon's disable deletes first.
func TestLonghornInUsePolicies(t *testing.T) {
	objs := longhornPolicies(t)
	marker := longhornMarker("true")

	t.Run("volumes: refuses while a Longhorn volume exists, naming it", func(t *testing.T) {
		p := longhornPolicy(t, objs, "longhorn-in-use-volumes")
		require.Equal(t, "Volume", p.paramKind)
		ok, msg, err := p.admit("longhorn-in-use", marker, map[string]interface{}{"metadata": map[string]interface{}{"name": "pvc-1"}})
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "Longhorn volume longhorn-system/pvc-1 exists: "+longhornWhy, msg)
	})

	t.Run("volumes: lets the delete through with no volume", func(t *testing.T) {
		ok, _, err := longhornPolicy(t, objs, "longhorn-in-use-volumes").admit("longhorn-in-use", marker)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("volumes: matches only the marker", func(t *testing.T) {
		ok, _, err := longhornPolicy(t, objs, "longhorn-in-use-volumes").admit("other", marker, map[string]interface{}{"metadata": map[string]interface{}{"name": "pvc-1"}})
		require.NoError(t, err)
		require.True(t, ok)
	})

	pv := func(name string, csi map[string]interface{}) map[string]interface{} {
		spec := map[string]interface{}{}
		if csi != nil {
			spec["csi"] = csi
		}
		return map[string]interface{}{"metadata": map[string]interface{}{"name": name}, "spec": spec}
	}

	t.Run("persistentvolumes: refuses while a PersistentVolume is on Longhorn's driver", func(t *testing.T) {
		p := longhornPolicy(t, objs, "longhorn-in-use-persistentvolumes")
		require.Equal(t, "PersistentVolume", p.paramKind)
		ok, msg, err := p.admit("longhorn-in-use", marker, pv("pvc-abc", map[string]interface{}{"driver": "driver.longhorn.io"}))
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "PersistentVolume pvc-abc is on Longhorn: "+longhornWhy, msg)
	})

	t.Run("persistentvolumes: another driver's volume, or one with no CSI, is no obstacle", func(t *testing.T) {
		p := longhornPolicy(t, objs, "longhorn-in-use-persistentvolumes")
		ok, _, err := p.admit("longhorn-in-use", marker, pv("ceph", map[string]interface{}{"driver": "rook-ceph.rbd.csi.ceph.com"}), pv("local", nil))
		require.NoError(t, err)
		require.True(t, ok)
	})

	uninstall := longhornPolicy(t, objs, "longhorn-in-use-uninstall")
	t.Run("uninstall: takes no params", func(t *testing.T) {
		require.Empty(t, uninstall.paramKind)
	})

	t.Run("uninstall: lets the delete through when the marker says allowUninstall", func(t *testing.T) {
		ok, _, err := uninstall.admit("longhorn-in-use", marker)
		require.NoError(t, err)
		require.True(t, ok)
	})

	for name, m := range map[string]map[string]interface{}{
		"allowUninstall false":  longhornMarker("false"),
		"no allowUninstall key": longhornMarker(""),
		"no data at all":        {"kind": "ConfigMap", "metadata": map[string]interface{}{"name": "longhorn-in-use"}},
	} {
		t.Run("uninstall: refuses with "+name+", saying how to recover", func(t *testing.T) {
			ok, msg, err := uninstall.admit("longhorn-in-use", m)
			require.NoError(t, err)
			require.False(t, ok)
			require.Equal(t, "allowUninstall is off, so the uninstall Job would refuse and hold the release. Upgrade the addon with allowUninstall=true first. "+
				"On an addon already deleting, set data.allowUninstall to true on this ConfigMap and the deleting-confirmation-flag Setting to true "+
				`(kubectl -n longhorn-system patch settings.longhorn.io deleting-confirmation-flag --type=merge -p {"value":"true"})`, msg)
		})
	}

	t.Run("every policy matches DELETE of the marker alone", func(t *testing.T) {
		for _, n := range []string{"longhorn-in-use-volumes", "longhorn-in-use-persistentvolumes", "longhorn-in-use-uninstall"} {
			p := longhornPolicy(t, objs, n)
			require.Equal(t, []string{"DELETE"}, p.ops, n)
			require.Equal(t, []string{"longhorn-in-use"}, p.names, n)
		}
	})
}
