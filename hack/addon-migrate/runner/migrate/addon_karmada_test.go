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
	"bytes"
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
	"time"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
	"github.com/google/cel-go/cel"
	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	lua "github.com/yuin/gopher-lua"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/util/version"
	"k8s.io/apiserver/pkg/cel/environment"
	luajson "layeh.com/gopher-json"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

var karmadaAddonDir = filepath.Join(catalogRoot, "experimental", "addons", "karmada")

// karmadaGuardrails are the objects the registrar applies into the control plane, as resources/guardrails.cue renders
// them.
func karmadaGuardrails(t *testing.T) []map[string]interface{} {
	t.Helper()
	src, err := os.ReadFile(filepath.Join(karmadaAddonDir, "resources", "guardrails.cue"))
	require.NoError(t, err)
	ctx := cuecontext.New()
	// A hidden field can't be looked up by path, so the test exports it under a regular one.
	v := ctx.CompileBytes(append(src, []byte("\nguardrailsForTest: _guardrails\n")...))
	require.NoError(t, v.Err())
	var out []map[string]interface{}
	require.NoError(t, v.LookupPath(cue.ParsePath("guardrailsForTest")).Decode(&out))
	return out
}

// karmadaVAP is a policy's match conditions and validations, ready to evaluate.
type karmadaVAP struct {
	ops         []string
	resources   []string
	conditions  []cel.Program
	validations [][2]cel.Program
	paramRef    map[string]interface{}
}

func compileCEL(t *testing.T, env *cel.Env, expr string) cel.Program {
	t.Helper()
	ast, iss := env.Compile(expr)
	require.NoError(t, iss.Err(), expr)
	prg, err := env.Program(ast)
	require.NoError(t, err)
	return prg
}

func karmadaPolicy(t *testing.T, name string) karmadaVAP {
	t.Helper()
	env, err := environment.MustBaseEnvSet(version.MajorMinor(1, 33)).Env(environment.StoredExpressions)
	require.NoError(t, err)
	env, err = env.Extend(
		cel.Variable("object", cel.DynType), cel.Variable("oldObject", cel.DynType),
		cel.Variable("params", cel.DynType), cel.Variable("request", cel.DynType),
	)
	require.NoError(t, err)
	p := karmadaVAP{}
	found := false
	for _, o := range karmadaGuardrails(t) {
		md := o["metadata"].(map[string]interface{})
		if md["name"] != name {
			continue
		}
		spec := o["spec"].(map[string]interface{})
		switch o["kind"] {
		case "ValidatingAdmissionPolicy":
			found = true
			require.Equal(t, "Fail", spec["failurePolicy"], "policy %s must fail closed", name)
			for _, r := range spec["matchConstraints"].(map[string]interface{})["resourceRules"].([]interface{}) {
				rule := r.(map[string]interface{})
				for _, op := range rule["operations"].([]interface{}) {
					p.ops = append(p.ops, op.(string))
				}
				for _, res := range rule["resources"].([]interface{}) {
					p.resources = append(p.resources, res.(string))
				}
			}
			if cs, ok := spec["matchConditions"].([]interface{}); ok {
				for _, c := range cs {
					p.conditions = append(p.conditions, compileCEL(t, env, c.(map[string]interface{})["expression"].(string)))
				}
			}
			for _, v := range spec["validations"].([]interface{}) {
				m := v.(map[string]interface{})
				p.validations = append(p.validations, [2]cel.Program{compileCEL(t, env, m["expression"].(string)), compileCEL(t, env, m["messageExpression"].(string))})
			}
		case "ValidatingAdmissionPolicyBinding":
			require.Equal(t, []interface{}{"Deny"}, spec["validationActions"])
			if pr, ok := spec["paramRef"].(map[string]interface{}); ok {
				p.paramRef = pr
			}
		}
	}
	require.True(t, found, "no policy %s", name)
	return p
}

// admit is the policy's answer for one request: "" when it admits, the message of the first refusal otherwise.
func (p karmadaVAP) admit(t *testing.T, user string, object, params map[string]interface{}) string {
	t.Helper()
	vars := map[string]interface{}{
		"object": object, "oldObject": nil, "params": params,
		"request": map[string]interface{}{"userInfo": map[string]interface{}{"username": user}},
	}
	for _, c := range p.conditions {
		out, _, err := c.Eval(vars)
		require.NoError(t, err)
		if out.Value() != true {
			return ""
		}
	}
	for _, v := range p.validations {
		out, _, err := v[0].Eval(vars)
		require.NoError(t, err)
		if out.Value() != true {
			msg, _, err := v[1].Eval(vars)
			require.NoError(t, err)
			return msg.Value().(string)
		}
	}
	return ""
}

func placement(clusters string) map[string]interface{} {
	return map[string]interface{}{"metadata": map[string]interface{}{"name": "karmada-placement"}, "data": map[string]interface{}{"clusters": clusters}}
}

func TestKarmadaGuardrailsPullOnly(t *testing.T) {
	p := karmadaPolicy(t, "karmada-pull-only")
	require.ElementsMatch(t, []string{"CREATE", "UPDATE"}, p.ops)
	require.Equal(t, []string{"clusters"}, p.resources)
	cluster := func(name, mode string, extra map[string]interface{}) map[string]interface{} {
		spec := map[string]interface{}{"syncMode": mode}
		for k, v := range extra {
			spec[k] = v
		}
		return map[string]interface{}{"metadata": map[string]interface{}{"name": name}, "spec": spec}
	}

	require.Empty(t, p.admit(t, "system:karmada:agent:m1", cluster("m1", "Pull", nil), nil), "an agent registering itself")
	require.Empty(t, p.admit(t, "system:admin", cluster("m1", "Pull", nil), nil), "the registrar setting labels")
	require.Contains(t, p.admit(t, "system:admin", cluster("m1", "Push", nil), nil), "Cluster m1 is in Push mode: this control plane takes members in Pull mode only")
	require.Contains(t, p.admit(t, "system:admin", cluster("m1", "Pull", map[string]interface{}{"secretRef": map[string]interface{}{"name": "m1"}}), nil), "names a Secret of the member's")
	require.Contains(t, p.admit(t, "system:admin", cluster("m1", "Pull", map[string]interface{}{"impersonatorSecretRef": map[string]interface{}{"name": "m1"}}), nil), "names a Secret of the member's")
	require.Equal(t, "system:karmada:agent:m1 may write only its own Cluster, not m2", p.admit(t, "system:karmada:agent:m1", cluster("m2", "Pull", nil), nil))
}

func TestKarmadaGuardrailsNoMemberSecrets(t *testing.T) {
	p := karmadaPolicy(t, "karmada-no-member-secrets")
	require.ElementsMatch(t, []string{"CREATE", "UPDATE"}, p.ops)
	require.Contains(t, p.admit(t, "system:admin", map[string]interface{}{"metadata": map[string]interface{}{"name": "m1"}}, nil), "Secrets in karmada-cluster hold member credentials")
}

func TestKarmadaGuardrailsPlacement(t *testing.T) {
	p := karmadaPolicy(t, "karmada-placement")
	require.Equal(t, map[string]interface{}{"name": "karmada-placement", "parameterNotFoundAction": "Deny"}, p.paramRef)
	pp := func(placement map[string]interface{}) map[string]interface{} {
		return map[string]interface{}{"metadata": map[string]interface{}{"name": "web", "namespace": "team-a"}, "spec": map[string]interface{}{"placement": placement}}
	}
	names := func(n ...interface{}) map[string]interface{} {
		return map[string]interface{}{"clusterAffinity": map[string]interface{}{"clusterNames": n}}
	}
	granted := placement("m1,m2")

	require.Empty(t, p.admit(t, "kubevela", pp(names("m1", "m2")), granted))
	require.Empty(t, p.admit(t, "kubevela", pp(map[string]interface{}{"clusterAffinity": map[string]interface{}{"labelSelector": map[string]interface{}{}}}), granted), "a label selector is left to the bindings")
	require.Equal(t, "namespace team-a may place onto m1, m2, which its member-grants name: PropagationPolicy web names m3",
		p.admit(t, "kubevela", pp(names("m1", "m3")), granted))
	require.Contains(t, p.admit(t, "kubevela", pp(map[string]interface{}{"clusterAffinities": []interface{}{
		map[string]interface{}{"affinityName": "a", "clusterNames": []interface{}{"m1"}},
		map[string]interface{}{"affinityName": "b", "clusterNames": []interface{}{"m9"}},
	}}), granted), "names m9", "affinity groups")
	require.Contains(t, p.admit(t, "kubevela", pp(map[string]interface{}{"replicaScheduling": map[string]interface{}{"weightPreference": map[string]interface{}{
		"staticWeightList": []interface{}{map[string]interface{}{"targetCluster": map[string]interface{}{"clusterNames": []interface{}{"m7"}}, "weight": 1}},
	}}}), granted), "names m7", "static weights")
	require.Contains(t, p.admit(t, "kubevela", pp(names("m1")), placement("")), "may place onto no member")
}

func TestKarmadaGuardrailsBindingPlacement(t *testing.T) {
	p := karmadaPolicy(t, "karmada-binding-placement")
	rb := func(clusters ...string) map[string]interface{} {
		var cs []interface{}
		for _, c := range clusters {
			cs = append(cs, map[string]interface{}{"name": c, "replicas": 3})
		}
		spec := map[string]interface{}{}
		if cs != nil {
			spec["clusters"] = cs
		}
		return map[string]interface{}{"metadata": map[string]interface{}{"name": "web-deployment", "namespace": "team-a"}, "spec": spec}
	}
	require.Empty(t, p.admit(t, "system:karmada:scheduler", rb(), placement("m1")), "an unscheduled binding")
	require.Empty(t, p.admit(t, "system:karmada:scheduler", rb("m1"), placement("m1,m2")))
	require.Equal(t, "namespace team-a may place onto m1: web-deployment was scheduled onto m2",
		p.admit(t, "system:karmada:scheduler", rb("m1", "m2"), placement("m1")))
}

func TestKarmadaGuardrailsJoinRequests(t *testing.T) {
	p := karmadaPolicy(t, "karmada-join-requests")
	csr := func(name, signer string) map[string]interface{} {
		return map[string]interface{}{"metadata": map[string]interface{}{"name": name}, "spec": map[string]interface{}{"signerName": signer}}
	}
	require.Empty(t, p.admit(t, "system:bootstrap:abc123", csr("karmada-agent-m1-abc123", "kubernetes.io/kube-apiserver-client"), nil))
	require.Empty(t, p.admit(t, "system:karmada:agent:m1", csr("m1-x7k2q", "kubernetes.io/kube-apiserver-client"), nil), "a renewal is the registrar's to judge")
	require.Contains(t, p.admit(t, "system:bootstrap:abc123", csr("rbac-generator", "kubernetes.io/kube-apiserver-client"), nil), "rbac-generator refused")
	require.Contains(t, p.admit(t, "system:bootstrap:abc123", csr("intruder-abc123", "kubernetes.io/kube-apiserver-client"), nil), "refused", "a name ending in the token's id alone")
	require.Contains(t, p.admit(t, "system:bootstrap:abc123", csr("karmada-agent-m1-zzz999", "kubernetes.io/kube-apiserver-client"), nil), "refused")
	require.Contains(t, p.admit(t, "system:bootstrap:abc123", csr("karmada-agent-m1-abc123", "kubernetes.io/kubelet-serving"), nil), "refused")
}

// --- the Application interpreter ---

// karmadaLua runs one of the interpreter's scripts, as Karmada's Lua VM does: JSON in, JSON out.
func karmadaLua(t *testing.T, script, fn string, args ...interface{}) interface{} {
	t.Helper()
	var ric map[string]interface{}
	for _, o := range karmadaGuardrails(t) {
		if o["kind"] == "ResourceInterpreterCustomization" {
			ric = o
		}
	}
	require.NotNil(t, ric)
	require.Equal(t, map[string]interface{}{"apiVersion": "core.oam.dev/v1beta1", "kind": "Application"}, ric["spec"].(map[string]interface{})["target"])
	src := ric["spec"].(map[string]interface{})["customizations"].(map[string]interface{})[script].(map[string]interface{})["luaScript"].(string)
	L := lua.NewState(lua.Options{SkipOpenLibs: true})
	defer L.Close()
	for _, lib := range []struct {
		n string
		f lua.LGFunction
	}{{lua.BaseLibName, lua.OpenBase}, {lua.TabLibName, lua.OpenTable}, {lua.StringLibName, lua.OpenString}, {lua.MathLibName, lua.OpenMath}} {
		require.NoError(t, L.CallByParam(lua.P{Fn: L.NewFunction(lib.f), NRet: 0, Protect: true}, lua.LString(lib.n)))
	}
	require.NoError(t, L.DoString(src))
	var largs []lua.LValue
	for _, a := range args {
		b, err := json.Marshal(a)
		require.NoError(t, err)
		v, err := luajson.Decode(L, b)
		require.NoError(t, err)
		largs = append(largs, v)
	}
	require.NoError(t, L.CallByParam(lua.P{Fn: L.GetGlobal(fn), NRet: 1, Protect: true}, largs...))
	ret := L.Get(-1)
	if b, ok := ret.(lua.LBool); ok {
		return bool(b)
	}
	b, err := luajson.Encode(ret)
	require.NoError(t, err)
	var out interface{}
	require.NoError(t, json.Unmarshal(b, &out))
	return out
}

func app(generation int, status map[string]interface{}) map[string]interface{} {
	o := map[string]interface{}{
		"apiVersion": "core.oam.dev/v1beta1", "kind": "Application",
		"metadata": map[string]interface{}{"name": "shop", "namespace": "team-a", "generation": generation},
		"spec":     map[string]interface{}{"components": []interface{}{}},
	}
	if status != nil {
		o["status"] = status
	}
	return o
}

func svc(name string, healthy bool) map[string]interface{} {
	return map[string]interface{}{"name": name, "healthy": healthy, "namespace": "team-a"}
}

func TestKarmadaApplicationHealth(t *testing.T) {
	health := func(o map[string]interface{}) interface{} {
		return karmadaLua(t, "healthInterpretation", "InterpretHealth", o)
	}
	running := map[string]interface{}{"status": "running", "observedGeneration": 2, "services": []interface{}{svc("web", true), svc("db", true)}}
	require.Equal(t, true, health(app(2, running)))
	require.Equal(t, false, health(app(3, running)), "a spec the member's KubeVela hasn't run yet")
	require.Equal(t, false, health(app(2, nil)), "no status yet")
	require.Equal(t, false, health(app(2, map[string]interface{}{"status": "runningWorkflow", "observedGeneration": 2})))
	require.Equal(t, false, health(app(2, map[string]interface{}{"status": "running", "observedGeneration": 2, "services": []interface{}{svc("web", true), svc("db", false)}})))
	require.Equal(t, true, health(app(2, map[string]interface{}{"status": "running", "observedGeneration": 2})), "an Application with no services yet")
}

func TestKarmadaApplicationStatus(t *testing.T) {
	t.Run("reflects what the member's KubeVela reports, the workflow trimmed", func(t *testing.T) {
		got := karmadaLua(t, "statusReflection", "ReflectStatus", app(2, map[string]interface{}{
			"status": "running", "observedGeneration": 2, "services": []interface{}{svc("web", true)},
			"workflow":         map[string]interface{}{"finished": true, "message": "", "steps": []interface{}{map[string]interface{}{"name": "deploy"}}, "contextBackend": map[string]interface{}{"name": "x"}},
			"appliedResources": []interface{}{map[string]interface{}{"kind": "Deployment"}},
		}))
		require.Equal(t, map[string]interface{}{
			"status": "running", "observedGeneration": float64(2), "services": []interface{}{map[string]interface{}{"name": "web", "healthy": true, "namespace": "team-a"}},
			"workflow": map[string]interface{}{"finished": true, "message": ""},
		}, got)
	})

	t.Run("aggregates the worst member's status and every member's services, each naming its member", func(t *testing.T) {
		got := karmadaLua(t, "statusAggregation", "AggregateStatus", app(2, nil), []interface{}{
			map[string]interface{}{"clusterName": "m1", "status": map[string]interface{}{"status": "running", "services": []interface{}{svc("web", true)}}},
			map[string]interface{}{"clusterName": "m2", "status": map[string]interface{}{"status": "workflowFailed", "services": []interface{}{svc("web", false)}}},
		}).(map[string]interface{})
		require.Equal(t, map[string]interface{}{
			"status": "workflowFailed", "observedGeneration": float64(2),
			"services": []interface{}{
				map[string]interface{}{"name": "web", "healthy": true, "namespace": "team-a", "cluster": "m1"},
				map[string]interface{}{"name": "web", "healthy": false, "namespace": "team-a", "cluster": "m2"},
			},
		}, got["status"])
	})

	t.Run("starting while a member has reported nothing, its generation not yet observed", func(t *testing.T) {
		got := karmadaLua(t, "statusAggregation", "AggregateStatus", app(2, nil), []interface{}{
			map[string]interface{}{"clusterName": "m1", "status": map[string]interface{}{"status": "running"}},
			map[string]interface{}{"clusterName": "m2"},
		}).(map[string]interface{})
		status := got["status"].(map[string]interface{})
		require.Equal(t, "starting", status["status"])
		require.NotContains(t, status, "observedGeneration")
	})
}

func TestKarmadaApplicationDependencies(t *testing.T) {
	a := app(1, nil)
	require.Equal(t, []interface{}{}, emptyList(karmadaLua(t, "dependencyInterpretation", "GetDependencies", a)), "an Application with an inline workflow takes nothing with it")
	a["spec"].(map[string]interface{})["workflow"] = map[string]interface{}{"ref": "release"}
	require.Equal(t, []interface{}{map[string]interface{}{"apiVersion": "core.oam.dev/v1alpha1", "kind": "Workflow", "namespace": "team-a", "name": "release"}},
		karmadaLua(t, "dependencyInterpretation", "GetDependencies", a))
}

// emptyList reads an empty Lua table, which encodes as an empty object or list, as a list.
func emptyList(v interface{}) interface{} {
	if m, ok := v.(map[string]interface{}); ok && len(m) == 0 {
		return []interface{}{}
	}
	return v
}

// --- the guards ---

func runKarmada(t *testing.T, phase Phase, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName("karmada"), "karmada", Format, addonEntries(t, "karmada"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "karmada", Phase: phase,
		Context: map[string]interface{}{"namespace": "karmada-system", "controlPlane": "karmada", "installWith": "vela"},
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func karmadaDeployment(namespace, name, image string, annotations map[string]string, owner string) *appsv1.Deployment {
	d := &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Annotations: annotations}}
	d.Spec.Template.Spec.Containers = []corev1.Container{{Name: "c", Image: image}}
	// The operator marks what it makes with labels, not owner references.
	if owner != "" {
		d.Labels = map[string]string{"app.kubernetes.io/managed-by": "karmada-operator", "app.kubernetes.io/instance": owner}
	}
	return d
}

func TestKarmadaExistingInstall(t *testing.T) {
	release := map[string]string{"meta.helm.sh/release-name": "karmada-operator"}
	t.Run("a cluster with no Karmada installs", func(t *testing.T) {
		out, err := runKarmada(t, PhaseGuard)
		require.NoError(t, err)
		require.Equal(t, "karmada guard: existing-install\n", out)
	})
	t.Run("the addon's operator and its control plane are no obstacle", func(t *testing.T) {
		_, err := runKarmada(t, PhaseGuard,
			karmadaDeployment("karmada-system", "karmada-operator", "docker.io/karmada/karmada-operator:v1.19.2", release, ""),
			karmadaDeployment("karmada-system", "karmada-controller-manager", "docker.io/karmada/karmada-controller-manager:v1.19.2", nil, "karmada"))
		require.NoError(t, err)
	})
	t.Run("refuses a control plane karmadactl init made", func(t *testing.T) {
		_, err := runKarmada(t, PhaseGuard, karmadaDeployment("karmada-system", "karmada-controller-manager", "docker.io/karmada/karmada-controller-manager:v1.19.2", nil, ""))
		require.EqualError(t, err, "existing-install refused: this cluster already runs Karmada that the karmada addon can't take over: "+
			"Deployment karmada-system/karmada-controller-manager. Nothing was changed. Enable the addon with chartInstall=false to use the crate's definitions with it, or remove it first")
	})
	t.Run("refuses another operator release, and a control plane of another Karmada resource", func(t *testing.T) {
		_, err := runKarmada(t, PhaseGuard,
			karmadaDeployment("ops", "karmada-operator", "docker.io/karmada/karmada-operator:v1.18.5", map[string]string{"meta.helm.sh/release-name": "ko"}, ""),
			karmadaDeployment("karmada-system", "other-controller-manager", "docker.io/karmada/karmada-controller-manager:v1.19.2", nil, "other"))
		require.ErrorContains(t, err, "can't take over: Deployment karmada-system/other-controller-manager, Deployment ops/karmada-operator (Helm release ko).")
	})
}

func karmadaResource(ready string, message string) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("operator.karmada.io/v1alpha1")
	u.SetKind("Karmada")
	u.SetNamespace("karmada-system")
	u.SetName("karmada")
	if ready != "" {
		_ = unstructured.SetNestedSlice(u.Object, []interface{}{map[string]interface{}{"type": "Ready", "status": ready, "reason": "R", "message": message}}, "status", "conditions")
	}
	return u
}

func registrarStatus(data map[string]string) *corev1.ConfigMap {
	return &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "karmada-registrar", Namespace: "karmada-system"}, Data: data}
}

func TestKarmadaControlPlaneReady(t *testing.T) {
	ready := map[string]string{"state": "Ready", "registeredAs": "karmada", "certificatesDaysLeft": "364", "certificatesNotAfter": "2027-12-19T00:00:00Z"}
	t.Run("passes once ready, registered and well within its certificates", func(t *testing.T) {
		_, err := runKarmada(t, PhaseVerify, karmadaResource("True", ""), registrarStatus(ready))
		require.NoError(t, err)
	})
	for _, tc := range []struct {
		name string
		objs []client.Object
		want string
	}{
		{"no control plane yet", []client.Object{registrarStatus(ready)}, "no Karmada karmada-system/karmada yet"},
		{"the operator still making it", []client.Object{karmadaResource("", ""), registrarStatus(ready)}, "reports no Ready condition yet"},
		{"not ready, with the operator's reason", []client.Object{karmadaResource("False", "etcd is not ready"), registrarStatus(ready)}, "Karmada karmada is not ready: etcd is not ready"},
		{"the registrar not running", []client.Object{karmadaResource("True", "")}, "no registrar status yet"},
		{"the registrar degraded, with its reason", []client.Object{karmadaResource("True", ""), registrarStatus(map[string]string{"state": "Degraded", "message": "can't read the guardrails"})}, "the registrar is Degraded: can't read the guardrails"},
		{"not registered with KubeVela", []client.Object{karmadaResource("True", ""), registrarStatus(map[string]string{"state": "Ready"})}, "hasn't registered karmada with KubeVela yet"},
		{"certificates running out", []client.Object{karmadaResource("True", ""), registrarStatus(map[string]string{"state": "Ready", "registeredAs": "karmada", "certificatesDaysLeft": "12", "certificatesNotAfter": "2027-01-01T00:00:00Z"})}, "certificates run out in 12 days (2027-01-01T00:00:00Z), and the operator doesn't renew them"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, err := runKarmada(t, PhaseVerify, tc.objs...)
			require.ErrorContains(t, err, tc.want)
		})
	}
}
