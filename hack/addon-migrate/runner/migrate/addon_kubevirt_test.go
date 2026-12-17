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
	"k8s.io/apimachinery/pkg/api/resource"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

// runKubeVirt runs one of the kubevirt addon's check phases as its Job runs it, against a cluster holding objs.
func runKubeVirt(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := clusterScopedCDI{fakeClient(append([]client.Object{migrations(OwnName("kubevirt"), "kubevirt", Format, addonEntries(t, "kubevirt"))}, objs...)...)}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "kubevirt", "installWith": "vela", "cdi": true, "emulation": false}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "kubevirt", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// clusterScopedCDI reads the CDI custom resource as the API server does, ignoring the namespace kube.#Read always sends:
// the fake client keeps every unstructured kind namespaced.
type clusterScopedCDI struct{ client.Client }

func (c clusterScopedCDI) Get(ctx context.Context, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
	if obj.GetObjectKind().GroupVersionKind().Kind == "CDI" {
		key.Namespace = ""
	}
	return c.Client.Get(ctx, key, obj, opts...)
}

func operator(namespace, name string, labels map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels}}
}

// custom is a KubeVirt or CDI custom resource with the phase and Available condition given; an empty phase has no status.
func custom(kind, phase, available string, labels map[string]string) *unstructured.Unstructured {
	return customProgressing(kind, phase, available, "False", labels)
}

// customProgressing is custom with its Progressing condition too, which is True through an upgrade.
func customProgressing(kind, phase, available, progressing string, labels map[string]string) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	if kind == "KubeVirt" {
		u.SetAPIVersion("kubevirt.io/v1")
		u.SetNamespace("kubevirt")
		u.SetName("kubevirt")
	} else {
		u.SetAPIVersion("cdi.kubevirt.io/v1beta1")
		u.SetName("cdi")
	}
	u.SetKind(kind)
	u.SetLabels(labels)
	if phase != "" {
		u.Object["status"] = map[string]interface{}{
			"phase":      phase,
			"conditions": []interface{}{
				map[string]interface{}{"type": "Available", "status": available, "message": "x"},
				map[string]interface{}{"type": "Progressing", "status": progressing, "message": "x"},
			},
		}
	}
	return u
}

// node is a node, marked schedulable by virt-handler or not, offering /dev/kvm through its device plugin or not.
func node(name string, handled, kvm bool) *corev1.Node {
	n := &corev1.Node{ObjectMeta: metav1.ObjectMeta{Name: name, Labels: map[string]string{}}}
	if handled {
		n.Labels["kubevirt.io/schedulable"] = "true"
	}
	n.Status.Allocatable = corev1.ResourceList{corev1.ResourceCPU: resource.MustParse("4")}
	if kvm {
		n.Status.Allocatable["devices.kubevirt.io/kvm"] = resource.MustParse("1k")
	} else if handled {
		n.Status.Allocatable["devices.kubevirt.io/kvm"] = resource.MustParse("0")
	}
	return n
}

var ours = map[string]string{"app.oam.dev/name": "addon-kubevirt"}

// TestKubeVirtExistingInstall runs the existing-install guard, ahead of every install.
func TestKubeVirtExistingInstall(t *testing.T) {
	t.Run("a cluster with neither installs", func(t *testing.T) {
		out, err := runKubeVirt(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Equal(t, "kubevirt guard: existing-install\n", out)
	})

	t.Run("the addon's own operators and custom resources are no obstacle", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseGuard, nil, operator("kubevirt", "virt-operator", ours), operator("cdi", "cdi-operator", ours),
			custom("KubeVirt", "Deployed", "True", ours), custom("CDI", "Deployed", "True", ours))
		require.NoError(t, err)
	})

	t.Run("refuses a KubeVirt someone else installed, naming it and the ways out", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseGuard, nil, operator("kubevirt", "virt-operator", nil), custom("KubeVirt", "Deployed", "True", nil))
		require.EqualError(t, err, "existing-install refused: this cluster already runs KubeVirt or CDI that the kubevirt addon didn't install: "+
			"Deployment kubevirt/virt-operator, KubeVirt kubevirt/kubevirt. Nothing was changed. "+
			"Enable the addon with installOperators=false to use it, or remove it first")
	})

	t.Run("refuses a CDI someone else installed", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseGuard, nil, operator("cdi", "cdi-operator", nil), custom("CDI", "Deployed", "True", nil))
		require.ErrorContains(t, err, "didn't install: Deployment cdi/cdi-operator, CDI cdi.")
	})

	t.Run("with cdi off, another's CDI is left alone", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseGuard, map[string]interface{}{"cdi": false}, operator("cdi", "cdi-operator", nil), custom("CDI", "Deployed", "True", nil))
		require.NoError(t, err)
	})
}

// TestKubeVirtKVM runs the kvm check, after every deploy.
func TestKubeVirtKVM(t *testing.T) {
	deployed := []client.Object{custom("KubeVirt", "Deployed", "True", ours), custom("CDI", "Deployed", "True", ours)}
	with := func(objs ...client.Object) []client.Object { return append(append([]client.Object{}, deployed...), objs...) }

	t.Run("passes once KubeVirt and CDI are up and a node offers /dev/kvm", func(t *testing.T) {
		out, err := runKubeVirt(t, PhaseVerify, nil, with(node("a", true, true), node("b", true, false))...)
		require.NoError(t, err)
		require.Equal(t, "kubevirt verify: kvm\n", out)
	})

	t.Run("refuses a cluster with no /dev/kvm, naming the way out", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, nil, with(node("a", true, false), node("b", false, false))...)
		require.EqualError(t, err, "kvm refused: no node here offers /dev/kvm (0 of 2 nodes). KubeVirt is installed, but no VM can start here. "+
			"Set emulation=true for a test cluster, or leave this cluster out of clusters")
	})

	t.Run("emulation lets a cluster with no /dev/kvm through", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, map[string]interface{}{"emulation": true}, with(node("a", true, false))...)
		require.NoError(t, err)
	})

	t.Run("waits for KubeVirt, saying where it is", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, nil, custom("KubeVirt", "Deploying", "False", ours), custom("CDI", "Deployed", "True", ours), node("a", true, true))
		require.EqualError(t, err, "kvm refused: KubeVirt isn't deployed here yet (phase Deploying): waiting for it")
	})

	t.Run("waits while KubeVirt upgrades, though it stays Deployed and Available", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, nil, customProgressing("KubeVirt", "Deployed", "True", "True", ours), custom("CDI", "Deployed", "True", ours), node("a", true, true))
		require.EqualError(t, err, "kvm refused: KubeVirt isn't deployed here yet (upgrading): waiting for it")
	})

	t.Run("waits while CDI upgrades", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, nil, custom("KubeVirt", "Deployed", "True", ours), customProgressing("CDI", "Deployed", "True", "True", ours), node("a", true, true))
		require.EqualError(t, err, "kvm refused: CDI isn't available here yet (upgrading): waiting for it")
	})

	t.Run("waits for a KubeVirt the operator hasn't reported on", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, nil, custom("KubeVirt", "", "", ours), node("a", true, true))
		require.EqualError(t, err, "kvm refused: KubeVirt isn't deployed here yet (phase not reported): waiting for it")
	})

	t.Run("waits for CDI", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, nil, custom("KubeVirt", "Deployed", "True", ours), custom("CDI", "Deploying", "False", ours), node("a", true, true))
		require.EqualError(t, err, "kvm refused: CDI isn't available here yet (phase Deploying): waiting for it")
	})

	t.Run("with cdi off, doesn't wait for CDI", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, map[string]interface{}{"cdi": false}, custom("KubeVirt", "Deployed", "True", ours), node("a", true, true))
		require.NoError(t, err)
	})

	t.Run("waits for virt-handler to mark a node", func(t *testing.T) {
		_, err := runKubeVirt(t, PhaseVerify, map[string]interface{}{"emulation": true}, with(node("a", false, false))...)
		require.EqualError(t, err, "kvm refused: no node runs KubeVirt's handler here yet: waiting for it")
	})
}
