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
	"testing"
	"time"

	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	rbacv1 "k8s.io/api/rbac/v1"
	schedulingv1 "k8s.io/api/scheduling/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

var vitessCRDs = []interface{}{"vitessclusters.planetscale.com", "etcdlockservers.planetscale.com"}

// runVitess runs one of the vitess addon's checks as its Job runs it, against a cluster holding objs.
func runVitess(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := vitessClusterScoped{fakeClient(append([]client.Object{migrations(OwnName("vitess"), "vitess", Format, addonEntries(t, "vitess"))}, objs...)...)}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "vitess-system", "installWith": "vela", "namespaces": []interface{}{}, "crds": vitessCRDs}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "vitess", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// vitessClusterScoped reads cluster-scoped kinds as the API server does, ignoring the namespace kube.#Read always sends.
type vitessClusterScoped struct{ client.Client }

func (c vitessClusterScoped) Get(ctx context.Context, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
	switch obj.GetObjectKind().GroupVersionKind().Kind {
	case "Namespace", "ClusterRole", "ClusterRoleBinding", "PriorityClass", "CustomResourceDefinition":
		key.Namespace = ""
	}
	return c.Client.Get(ctx, key, obj, opts...)
}

var addonVitess = map[string]string{"app.oam.dev/name": "addon-vitess"}

func vitessOperator(namespace, name, image string, labels map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels},
		Spec: appsv1.DeploymentSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "vitess-operator", Image: image}},
		}}},
	}
}

// TestVitessExistingInstall runs the existing-install guard, ahead of every install.
func TestVitessExistingInstall(t *testing.T) {
	t.Run("a cluster with no vitess-operator installs", func(t *testing.T) {
		out, err := runVitess(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})

	t.Run("the addon's own operator and objects are no obstacle", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, nil,
			vitessOperator("vitess-system", "vitess-operator", "planetscale/vitess-operator:v2.17.2", addonVitess),
			&rbacv1.ClusterRole{ObjectMeta: metav1.ObjectMeta{Name: "vitess-operator", Labels: addonVitess}},
			&schedulingv1.PriorityClass{ObjectMeta: metav1.ObjectMeta{Name: "vitess", Labels: addonVitess}})
		require.NoError(t, err)
	})

	t.Run("refuses Vitess's own operator.yaml, naming it and the ways out", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, nil,
			vitessOperator("default", "vitess-operator", "planetscale/vitess-operator:v2.17.2", nil),
			&rbacv1.ClusterRole{ObjectMeta: metav1.ObjectMeta{Name: "vitess-operator"}})
		require.EqualError(t, err, "existing-install refused: this cluster already runs vitess-operator that the vitess addon didn't install: "+
			"Deployment default/vitess-operator. Nothing was changed. "+
			"Enable the addon with installOperator=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("finds an operator under another name by its image", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, nil, vitessOperator("db", "mysql-operator", "registry.example.com/planetscale/vitess-operator@sha256:abc", nil))
		require.ErrorContains(t, err, "Deployment db/mysql-operator.")
	})

	t.Run("finds an operator by its name, whatever its image", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, nil, vitessOperator("db", "vitess-operator", "registry.example.com/ps/operator:v2.17.2", nil))
		require.ErrorContains(t, err, "Deployment db/vitess-operator.")
	})

	t.Run("looks only at vitess-operator", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, nil, vitessOperator("db", "vitess-operator-docs", "nginx:1.29", nil))
		require.NoError(t, err)
	})

	t.Run("refuses what another install left behind under the addon's names", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, nil,
			&rbacv1.ClusterRoleBinding{ObjectMeta: metav1.ObjectMeta{Name: "vitess-operator"}},
			&schedulingv1.PriorityClass{ObjectMeta: metav1.ObjectMeta{Name: "vitess"}})
		require.EqualError(t, err, "existing-install refused: this cluster holds vitess-operator's ClusterRoleBinding vitess-operator, PriorityClass vitess, which the vitess addon didn't make: "+
			"another install left them, or still uses them. Nothing was changed. Delete them first, or enable the addon with installOperator=false")
	})
}

// TestVitessNamespacesExist runs the namespaces-exist guard, ahead of every install.
func TestVitessNamespacesExist(t *testing.T) {
	ns := func(n string) *corev1.Namespace { return &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: n}} }

	t.Run("passes when every listed namespace exists", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, map[string]interface{}{"namespaces": []interface{}{"payments", "orders"}}, ns("payments"), ns("orders"))
		require.NoError(t, err)
	})

	t.Run("refuses a namespace that doesn't exist, before anything changes", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, map[string]interface{}{"namespaces": []interface{}{"payments", "orders"}}, ns("orders"))
		require.EqualError(t, err, "namespaces-exist refused: namespaces lists payments, which doesn't exist on this cluster. Nothing was changed. Create it first, or take it out of namespaces")
	})

	t.Run("reads nothing with no namespace to check", func(t *testing.T) {
		_, err := runVitess(t, PhaseGuard, nil)
		require.NoError(t, err)
	})
}

func crd(name string, established bool) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("apiextensions.k8s.io/v1")
	u.SetKind("CustomResourceDefinition")
	u.SetName(name)
	if established {
		_ = unstructured.SetNestedSlice(u.Object, []interface{}{map[string]interface{}{"type": "Established", "status": "True"}}, "status", "conditions")
	}
	return u
}

func readyOperator(ready int32) *appsv1.Deployment {
	d := vitessOperator("vitess-system", "vitess-operator", "planetscale/vitess-operator:v2.17.2", addonVitess)
	one := int32(1)
	d.Spec.Replicas = &one
	d.Status.ReadyReplicas = ready
	return d
}

var operatorLock = &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "vitess-operator-lock", Namespace: "vitess-system"}}

func operatorPod(reason string) *corev1.Pod {
	return &corev1.Pod{
		ObjectMeta: metav1.ObjectMeta{Name: "vitess-operator-abc", Namespace: "vitess-system", Labels: map[string]string{"app": "vitess-operator"}},
		Status: corev1.PodStatus{ContainerStatuses: []corev1.ContainerStatus{{
			Name: "vitess-operator", State: corev1.ContainerState{Waiting: &corev1.ContainerStateWaiting{Reason: reason}},
		}}},
	}
}

// TestVitessOperatorReady runs the operator-ready check, after every deploy.
func TestVitessOperatorReady(t *testing.T) {
	t.Run("passes once the CRDs are established and the operator leads", func(t *testing.T) {
		_, err := runVitess(t, PhaseVerify, nil, crd("vitessclusters.planetscale.com", true), crd("etcdlockservers.planetscale.com", true), readyOperator(1), operatorLock)
		require.NoError(t, err)
	})

	t.Run("waits for a CRD", func(t *testing.T) {
		_, err := runVitess(t, PhaseVerify, nil, crd("vitessclusters.planetscale.com", true), crd("etcdlockservers.planetscale.com", false), readyOperator(1), operatorLock)
		require.ErrorContains(t, err, "vitess-operator isn't running yet: CRD etcdlockservers.planetscale.com isn't established yet: waiting for it")
	})

	t.Run("says an image pull that fails is the amd64-only images, and what to do", func(t *testing.T) {
		_, err := runVitess(t, PhaseVerify, nil, crd("vitessclusters.planetscale.com", true), crd("etcdlockservers.planetscale.com", true), readyOperator(0), operatorPod("ImagePullBackOff"))
		require.ErrorContains(t, err, "vitess-operator isn't running yet: operator 0 of 1 ready, pod vitess-operator-abc ImagePullBackOff: "+
			"Vitess publishes amd64 images only, so on an arm64 node the pull finds no image for it. Select amd64 nodes with nodeSelector: waiting for it")
	})

	t.Run("waits for a pod that is still starting, without blaming the image", func(t *testing.T) {
		_, err := runVitess(t, PhaseVerify, nil, crd("vitessclusters.planetscale.com", true), crd("etcdlockservers.planetscale.com", true), readyOperator(0), operatorPod("ContainerCreating"))
		require.ErrorContains(t, err, "operator 0 of 1 ready, pod vitess-operator-abc ContainerCreating: waiting for it")
	})

	t.Run("waits for the operator with no pod yet", func(t *testing.T) {
		_, err := runVitess(t, PhaseVerify, nil, crd("vitessclusters.planetscale.com", true), crd("etcdlockservers.planetscale.com", true), readyOperator(0), operatorLock)
		require.ErrorContains(t, err, "vitess-operator isn't running yet: operator 0 of 1 ready: waiting for it")
	})

	t.Run("waits for the leader lock", func(t *testing.T) {
		_, err := runVitess(t, PhaseVerify, nil, crd("vitessclusters.planetscale.com", true), crd("etcdlockservers.planetscale.com", true), readyOperator(1))
		require.ErrorContains(t, err, "the operator hasn't taken its leader lock yet (ConfigMap vitess-system/vitess-operator-lock)")
	})

	t.Run("waits for the Deployment itself", func(t *testing.T) {
		_, err := runVitess(t, PhaseVerify, nil, crd("vitessclusters.planetscale.com", true), crd("etcdlockservers.planetscale.com", true))
		require.ErrorContains(t, err, "vitess-operator isn't running yet: no operator Deployment yet: ")
	})
}
