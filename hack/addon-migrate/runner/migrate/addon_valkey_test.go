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
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
	"github.com/google/cel-go/cel"
	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/util/version"
	celconfig "k8s.io/apiserver/pkg/apis/cel"
	"k8s.io/apiserver/pkg/cel/environment"
	"k8s.io/apiserver/pkg/cel/library"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

var valkeyCRDs = []interface{}{"valkeys.hyperspike.io", "valkeyusers.hyperspike.io"}

// runValkey runs one of the valkey addon's checks as its Job runs it, against a cluster holding objs.
func runValkey(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := valkeyClusterScoped{fakeClient(append([]client.Object{migrations(OwnName("valkey"), "valkey", Format, addonEntries(t, "valkey"))}, objs...)...)}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{
		"namespace": "valkey-system", "installWith": "vela", "namespaces": []interface{}{}, "release": "valkey",
		"crds": valkeyCRDs, "deployment": "valkey-operator-controller-manager",
	}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "valkey", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// valkeyClusterScoped reads cluster-scoped kinds as the API server does, ignoring the namespace kube.#Read always sends.
type valkeyClusterScoped struct{ client.Client }

func (c valkeyClusterScoped) Get(ctx context.Context, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
	switch obj.GetObjectKind().GroupVersionKind().Kind {
	case "Namespace", "CustomResourceDefinition":
		key.Namespace = ""
	}
	return c.Client.Get(ctx, key, obj, opts...)
}

var addonValkey = map[string]string{"app.oam.dev/name": "addon-valkey"}

func valkeyOperator(namespace, name, image string, labels, annotations map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels, Annotations: annotations},
		Spec: appsv1.DeploymentSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "manager", Image: image}},
		}}},
	}
}

func valkeyHelmAnnotations(name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": "valkey-system"}
}

const valkeyImage = "ghcr.io/hyperspike/valkey-operator:v0.5.4"

// TestValkeyExistingInstall runs the existing-install guard, ahead of every install.
func TestValkeyExistingInstall(t *testing.T) {
	t.Run("a cluster with no valkey-operator installs", func(t *testing.T) {
		out, err := runValkey(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})

	t.Run("the addon's own operator is no obstacle", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil, valkeyOperator("valkey-system", "valkey-operator-controller-manager", valkeyImage, addonValkey, valkeyHelmAnnotations("valkey")))
		require.NoError(t, err)
	})

	t.Run("the addon's own operator with no Helm release, as Argo CD installs it, is no obstacle", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil, valkeyOperator("valkey-system", "valkey-operator-controller-manager", valkeyImage, addonValkey, nil))
		require.NoError(t, err)
	})

	t.Run("lets be the release in its namespace that releaseName takes over", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, map[string]interface{}{"release": "valkey-operator"},
			valkeyOperator("valkey-system", "valkey-operator-controller-manager", valkeyImage, nil, valkeyHelmAnnotations("valkey-operator")))
		require.NoError(t, err)
	})

	t.Run("refuses a Helm release under another name, naming it and the ways out", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil, valkeyOperator("valkey-system", "valkey-operator-controller-manager", valkeyImage, nil, valkeyHelmAnnotations("valkey-operator")))
		require.EqualError(t, err, "existing-install refused: this cluster already runs a valkey-operator that the valkey addon can't take over: "+
			"Deployment valkey-system/valkey-operator-controller-manager (Helm release valkey-operator). Nothing was changed. "+
			"Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses the project's install.yaml in its own namespace", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil, valkeyOperator("valkey-operator-system", "valkey-operator-controller-manager", valkeyImage, nil, nil))
		require.ErrorContains(t, err, "Deployment valkey-operator-system/valkey-operator-controller-manager. Nothing was changed.")
	})

	t.Run("refuses the addon's release name in another namespace", func(t *testing.T) {
		d := valkeyOperator("cache", "valkey-operator-controller-manager", valkeyImage, nil, map[string]string{"meta.helm.sh/release-name": "valkey"})
		_, err := runValkey(t, PhaseGuard, nil, d)
		require.ErrorContains(t, err, "Deployment cache/valkey-operator-controller-manager (Helm release valkey).")
	})

	t.Run("finds an operator under another name by its image", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil, valkeyOperator("cache", "kv-operator", "registry.example.com/hyperspike/valkey-operator@sha256:abc", nil, nil))
		require.ErrorContains(t, err, "Deployment cache/kv-operator.")
	})

	t.Run("finds an operator by its name, whatever its image", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil, valkeyOperator("cache", "valkey-operator", "registry.example.com/kv/manager:v1", nil, nil))
		require.ErrorContains(t, err, "Deployment cache/valkey-operator.")
	})

	t.Run("looks only at valkey-operator, not Valkey itself or Spotahome's redis-operator", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil,
			valkeyOperator("cache", "valkey", "ghcr.io/hyperspike/valkey:9.2.1", nil, nil),
			valkeyOperator("redis", "redis-operator", "quay.io/spotahome/redis-operator:v1.2.4", nil, nil))
		require.NoError(t, err)
	})

	t.Run("names every operator it found", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil,
			valkeyOperator("a", "valkey-operator", valkeyImage, nil, nil),
			valkeyOperator("b", "valkey-operator", valkeyImage, nil, nil))
		require.ErrorContains(t, err, "Deployment a/valkey-operator, Deployment b/valkey-operator.")
	})
}

// TestValkeyNamespacesExist runs the namespaces-exist guard, ahead of every install.
func TestValkeyNamespacesExist(t *testing.T) {
	ns := func(n string) *corev1.Namespace { return &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: n}} }

	t.Run("passes when every listed namespace exists", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, map[string]interface{}{"namespaces": []interface{}{"payments", "orders"}}, ns("payments"), ns("orders"))
		require.NoError(t, err)
	})

	t.Run("refuses a namespace that doesn't exist, before anything changes", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, map[string]interface{}{"namespaces": []interface{}{"payments", "orders"}}, ns("orders"))
		require.EqualError(t, err, "namespaces-exist refused: namespaces lists payments, which doesn't exist on this cluster. Nothing was changed. Create it first, or take it out of namespaces")
	})

	t.Run("reads nothing with no namespace to check", func(t *testing.T) {
		_, err := runValkey(t, PhaseGuard, nil)
		require.NoError(t, err)
	})
}

func valkeyCRD(name string, established bool) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("apiextensions.k8s.io/v1")
	u.SetKind("CustomResourceDefinition")
	u.SetName(name)
	if established {
		_ = unstructured.SetNestedSlice(u.Object, []interface{}{map[string]interface{}{"type": "Established", "status": "True"}}, "status", "conditions")
	}
	return u
}

func readyValkeyOperator(want *int32, ready int32) *appsv1.Deployment {
	d := valkeyOperator("valkey-system", "valkey-operator-controller-manager", valkeyImage, addonValkey, nil)
	d.Spec.Replicas = want
	d.Status.ReadyReplicas = ready
	return d
}

func valkeyOperatorPod(reason string) *corev1.Pod {
	return &corev1.Pod{
		ObjectMeta: metav1.ObjectMeta{Name: "valkey-operator-controller-manager-abc", Namespace: "valkey-system", Labels: map[string]string{
			"control-plane": "controller-manager", "app.kubernetes.io/name": "valkey-operator",
		}},
		Status: corev1.PodStatus{ContainerStatuses: []corev1.ContainerStatus{{
			Name: "manager", State: corev1.ContainerState{Waiting: &corev1.ContainerStateWaiting{Reason: reason}},
		}}},
	}
}

// TestValkeyOperatorReady runs the operator-ready check, after every deploy.
func TestValkeyOperatorReady(t *testing.T) {
	one, two := int32(1), int32(2)
	crds := []client.Object{valkeyCRD("valkeys.hyperspike.io", true), valkeyCRD("valkeyusers.hyperspike.io", true)}
	with := func(objs ...client.Object) []client.Object { return append(append([]client.Object{}, crds...), objs...) }

	t.Run("passes once the CRDs are established and the operator is ready", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, with(readyValkeyOperator(&one, 1))...)
		require.NoError(t, err)
	})

	t.Run("a Deployment with no replicas set wants one", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, with(readyValkeyOperator(nil, 1))...)
		require.NoError(t, err)
	})

	t.Run("waits for every replica asked for", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, with(readyValkeyOperator(&two, 1))...)
		require.ErrorContains(t, err, "valkey-operator isn't running yet: operator 1 of 2 ready: waiting for it")
	})

	t.Run("waits for a CRD, naming it", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, valkeyCRD("valkeys.hyperspike.io", true), valkeyCRD("valkeyusers.hyperspike.io", false), readyValkeyOperator(&one, 1))
		require.ErrorContains(t, err, "valkey-operator isn't running yet: CRD valkeyusers.hyperspike.io isn't established yet: waiting for it")
	})

	t.Run("waits for a CRD that isn't there yet", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, valkeyCRD("valkeys.hyperspike.io", true), readyValkeyOperator(&one, 1))
		require.ErrorContains(t, err, "CRD valkeyusers.hyperspike.io isn't established yet")
	})

	t.Run("names what keeps the operator's pod waiting", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, with(readyValkeyOperator(&one, 0), valkeyOperatorPod("ImagePullBackOff"))...)
		require.ErrorContains(t, err, "valkey-operator isn't running yet: operator 0 of 1 ready, pod valkey-operator-controller-manager-abc ImagePullBackOff: waiting for it")
	})

	t.Run("waits for the operator with no pod yet", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, with(readyValkeyOperator(&one, 0))...)
		require.ErrorContains(t, err, "valkey-operator isn't running yet: operator 0 of 1 ready: waiting for it")
	})

	t.Run("waits for the Deployment itself", func(t *testing.T) {
		_, err := runValkey(t, PhaseVerify, nil, crds...)
		require.ErrorContains(t, err, "valkey-operator isn't running yet: no operator Deployment yet: ")
	})
}

// valkeyPolicies evaluates the valkey addon's resources/policies.cue expression expr, as its template does.
func valkeyPolicies(t *testing.T, expr string) []map[string]interface{} {
	t.Helper()
	src, err := os.ReadFile(filepath.Join(catalogRoot, "experimental", "addons", "valkey", "resources", "policies.cue"))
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

var valkeyCELEnv = func() *cel.Env {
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

// valkeyCEL evaluates a policy expression as the API server does, within its cost limit per expression.
func valkeyCEL(t *testing.T, expr string, act map[string]interface{}) interface{} {
	t.Helper()
	ast, iss := valkeyCELEnv.Compile(expr)
	require.NoError(t, iss.Err(), "compile %q", expr)
	prg, err := valkeyCELEnv.Program(ast, cel.CostLimit(celconfig.PerCallLimit), cel.CostTracking(&library.CostEstimator{}))
	require.NoError(t, err)
	out, _, err := prg.Eval(act)
	require.NoError(t, err, "eval %q", expr)
	return out.Value()
}

func TestValkeyInUse(t *testing.T) {
	objs := valkeyPolicies(t, `(#InUse & {marker: "valkey-in-use", namespace: "valkey-system", namespaces: ["valkey", "payments"]}).out`)
	policy := func(name string) map[string]interface{} {
		for _, o := range objs {
			if o["kind"] == "ValidatingAdmissionPolicy" && o["metadata"].(map[string]interface{})["name"] == name {
				return o["spec"].(map[string]interface{})
			}
		}
		t.Fatalf("no ValidatingAdmissionPolicy %s", name)
		return nil
	}
	marker := map[string]interface{}{"apiVersion": "v1", "kind": "ConfigMap", "metadata": map[string]interface{}{"name": "valkey-in-use", "namespace": "valkey-system"}}

	for kind, plural := range map[string]string{"Valkey": "valkeys", "ValkeyUser": "valkeyusers"} {
		t.Run(kind+": fails closed over the marker's deletion alone, taking each "+kind+" as a parameter", func(t *testing.T) {
			spec := policy("valkey-in-use-" + plural)
			require.Equal(t, "Fail", spec["failurePolicy"])
			require.Equal(t, map[string]interface{}{"apiVersion": "hyperspike.io/v1", "kind": kind}, spec["paramKind"])
			require.Equal(t, []interface{}{map[string]interface{}{
				"apiGroups": []interface{}{""}, "apiVersions": []interface{}{"v1"}, "resources": []interface{}{"configmaps"},
				"operations": []interface{}{"DELETE"}, "resourceNames": []interface{}{"valkey-in-use"},
			}}, spec["matchConstraints"].(map[string]interface{})["resourceRules"])
		})

		t.Run(kind+": refuses once per object found, naming it and what to do", func(t *testing.T) {
			v := policy("valkey-in-use-" + plural)["validations"].([]interface{})
			require.Len(t, v, 1)
			m := v[0].(map[string]interface{})
			params := map[string]interface{}{"apiVersion": "hyperspike.io/v1", "kind": kind, "metadata": map[string]interface{}{"name": "cache", "namespace": "payments"}}
			act := map[string]interface{}{"object": nil, "oldObject": marker, "params": params}
			require.Equal(t, false, valkeyCEL(t, m["expression"].(string), act))
			require.Equal(t, kind+" payments/cache exists: the valkey addon runs the operator that manages it, and only the operator finalizes it. "+
				"Delete the Valkey components first, then disable again", valkeyCEL(t, m["messageExpression"].(string), act))
		})
	}

	t.Run("a binding per namespace and kind, reading that namespace, for the marker's namespace", func(t *testing.T) {
		var bindings []string
		for _, o := range objs {
			if o["kind"] != "ValidatingAdmissionPolicyBinding" {
				continue
			}
			spec := o["spec"].(map[string]interface{})
			ref := spec["paramRef"].(map[string]interface{})
			require.Equal(t, "Allow", ref["parameterNotFoundAction"])
			require.Equal(t, map[string]interface{}{}, ref["selector"])
			require.Equal(t, []interface{}{"Deny"}, spec["validationActions"])
			require.Equal(t, map[string]interface{}{"namespaceSelector": map[string]interface{}{"matchLabels": map[string]interface{}{"kubernetes.io/metadata.name": "valkey-system"}}}, spec["matchResources"])
			bindings = append(bindings, fmt.Sprintf("%s:%s", spec["policyName"], ref["namespace"]))
		}
		require.ElementsMatch(t, []string{
			"valkey-in-use-valkeys:valkey", "valkey-in-use-valkeys:payments",
			"valkey-in-use-valkeyusers:valkey", "valkey-in-use-valkeyusers:payments",
		}, bindings)
	})
}
