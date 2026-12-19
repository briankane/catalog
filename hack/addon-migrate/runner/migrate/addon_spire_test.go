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
	storagev1 "k8s.io/api/storage/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
)

// runSpire runs one of the spire addon's checks as its Job runs it, against a cluster holding objs.
func runSpire(t *testing.T, phase Phase, objs ...client.Object) (string, error) {
	t.Helper()
	cli := spireCluster(append([]client.Object{migrations(OwnName("spire"), "spire", Format, addonEntries(t, "spire"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{
		"namespace": "spire-mgmt", "installWith": "vela",
		"releaseNamespace": "spire-mgmt", "release": "spire",
		"serverNamespace": "spire-server", "systemNamespace": "spire-system",
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "spire", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// spireCluster is a fake cluster that reads CSIDriver as the API server does: the kube provider reads a cluster-scoped
// object under the namespace default, which the real client drops for a cluster-scoped kind and the fake one keeps.
func spireCluster(objs ...client.Object) client.Client {
	return interceptor.NewClient(fake.NewClientBuilder().WithObjects(objs...).Build(), interceptor.Funcs{
		Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
			if obj.GetObjectKind().GroupVersionKind().Kind == "CSIDriver" {
				key.Namespace = ""
			}
			return c.Get(ctx, key, obj, opts...)
		},
	})
}

func spireMeta(name, namespace, component string, labels, annotations map[string]string) metav1.ObjectMeta {
	l := map[string]string{"app.kubernetes.io/name": component}
	for k, v := range labels {
		l[k] = v
	}
	return metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: l, Annotations: annotations}
}

func spireServer(namespace string, labels, annotations map[string]string) *appsv1.StatefulSet {
	return &appsv1.StatefulSet{ObjectMeta: spireMeta("spire-server", namespace, "server", labels, annotations)}
}

func spireAgent(namespace string, labels, annotations map[string]string) *appsv1.DaemonSet {
	return &appsv1.DaemonSet{ObjectMeta: spireMeta("spire-agent", namespace, "agent", labels, annotations)}
}

func spireDriver(labels, annotations map[string]string) *storagev1.CSIDriver {
	return &storagev1.CSIDriver{ObjectMeta: metav1.ObjectMeta{Name: "csi.spiffe.io", Labels: labels, Annotations: annotations}}
}

func spireRelease(namespace, name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": namespace}
}

var spireOurs = map[string]string{"app.oam.dev/name": "addon-spire"}

// TestSpireExistingInstall runs the existing-install guard, ahead of every install.
func TestSpireExistingInstall(t *testing.T) {
	t.Run("a cluster with no SPIRE installs", func(t *testing.T) {
		out, err := runSpire(t, PhaseGuard)
		require.NoError(t, err)
		require.Equal(t, "spire guard: existing-install\n", out)
	})

	t.Run("the addon's own SPIRE is no obstacle", func(t *testing.T) {
		rel := spireRelease("spire-mgmt", "spire")
		_, err := runSpire(t, PhaseGuard, spireServer("spire-server", spireOurs, rel), spireAgent("spire-system", spireOurs, rel), spireDriver(spireOurs, rel))
		require.NoError(t, err)
	})

	t.Run("the addon's own SPIRE installed with Argo CD is no obstacle", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "spire:apps/StatefulSet:spire-server/spire-server"}
		_, err := runSpire(t, PhaseGuard, spireServer("spire-server", nil, argo))
		require.NoError(t, err)
	})

	t.Run("a plain helm install of the spire release in spire-mgmt is taken over", func(t *testing.T) {
		rel := spireRelease("spire-mgmt", "spire")
		_, err := runSpire(t, PhaseGuard, spireServer("spire-server", nil, rel), spireAgent("spire-system", nil, rel), spireDriver(nil, rel))
		require.NoError(t, err)
	})

	t.Run("refuses SPIRE from another release, naming each object and the ways out", func(t *testing.T) {
		rel := spireRelease("security", "spire")
		_, err := runSpire(t, PhaseGuard, spireServer("spire-server", nil, rel), spireDriver(nil, rel))
		require.EqualError(t, err, "existing-install refused: this cluster already runs SPIRE that the spire addon didn't install: "+
			"statefulset spire-server/spire-server (Helm release security/spire), csidriver csi.spiffe.io (Helm release security/spire). "+
			"Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses a release of another name in spire-mgmt", func(t *testing.T) {
		_, err := runSpire(t, PhaseGuard, spireAgent("spire-system", nil, spireRelease("spire-mgmt", "identity")))
		require.ErrorContains(t, err, "daemonset spire-system/spire-agent (Helm release spire-mgmt/identity)")
	})

	t.Run("refuses SPIRE from manifests", func(t *testing.T) {
		_, err := runSpire(t, PhaseGuard, spireServer("spire", nil, nil))
		require.ErrorContains(t, err, "statefulset spire/spire-server. Nothing was changed")
	})

	t.Run("refuses SPIRE's CSI driver alone, as another SPIRE's", func(t *testing.T) {
		_, err := runSpire(t, PhaseGuard, spireDriver(nil, nil))
		require.ErrorContains(t, err, "csidriver csi.spiffe.io. Nothing was changed")
	})

	t.Run("an Argo CD Application of another name is not the addon's", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "identity:apps/StatefulSet:spire-server/spire-server"}
		_, err := runSpire(t, PhaseGuard, spireServer("spire-server", nil, argo))
		require.ErrorContains(t, err, "statefulset spire-server/spire-server")
	})

	t.Run("looks only at what the SPIRE charts label as server and agent", func(t *testing.T) {
		other := &appsv1.StatefulSet{ObjectMeta: metav1.ObjectMeta{Name: "spire-server", Namespace: "x", Labels: map[string]string{"app.kubernetes.io/name": "postgres"}}}
		_, err := runSpire(t, PhaseGuard, other)
		require.NoError(t, err)
	})
}

func readyServer(replicas, ready int32) *appsv1.StatefulSet {
	return &appsv1.StatefulSet{
		ObjectMeta: metav1.ObjectMeta{Name: "spire-server", Namespace: "spire-server"},
		Spec:       appsv1.StatefulSetSpec{Replicas: &replicas},
		Status:     appsv1.StatefulSetStatus{ReadyReplicas: ready},
	}
}

func readyAgents(desired, ready int32) *appsv1.DaemonSet {
	return &appsv1.DaemonSet{
		ObjectMeta: metav1.ObjectMeta{Name: "spire-agent", Namespace: "spire-system"},
		Status:     appsv1.DaemonSetStatus{DesiredNumberScheduled: desired, NumberReady: ready},
	}
}

func bundle(data string) *corev1.ConfigMap {
	return &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "spire-bundle", Namespace: "spire-system"}, Data: map[string]string{"bundle.spiffe": data}}
}

// TestSpireAgentsReady runs the agents-ready verify, after every deploy.
func TestSpireAgentsReady(t *testing.T) {
	t.Run("passes once the server, every agent and the bundle are there", func(t *testing.T) {
		out, err := runSpire(t, PhaseVerify, readyServer(1, 1), readyAgents(3, 3), bundle(`{"keys":[]}`))
		require.NoError(t, err)
		require.Equal(t, "spire verify: agents-ready\n", out)
	})

	t.Run("waits for a server that isn't there", func(t *testing.T) {
		_, err := runSpire(t, PhaseVerify, readyAgents(1, 1), bundle("x"))
		require.ErrorContains(t, err, "SPIRE isn't ready yet, no server yet:")
	})

	t.Run("waits for every server replica", func(t *testing.T) {
		_, err := runSpire(t, PhaseVerify, readyServer(3, 2), readyAgents(1, 1), bundle("x"))
		require.ErrorContains(t, err, "SPIRE isn't ready yet, server 2 of 3 ready: kubectl -n spire-server logs statefulset/spire-server -c spire-server: waiting for it")
	})

	t.Run("names agents scheduled nowhere", func(t *testing.T) {
		_, err := runSpire(t, PhaseVerify, readyServer(1, 1), readyAgents(0, 0), bundle("x"))
		require.ErrorContains(t, err, "the agents are scheduled on no node: check agentTolerations")
	})

	t.Run("waits for an agent on every node", func(t *testing.T) {
		_, err := runSpire(t, PhaseVerify, readyServer(1, 1), readyAgents(3, 1), bundle("x"))
		require.ErrorContains(t, err, "agents ready on 1 of 3 nodes")
	})

	t.Run("waits for the trust bundle", func(t *testing.T) {
		_, err := runSpire(t, PhaseVerify, readyServer(1, 1), readyAgents(1, 1), bundle(""))
		require.ErrorContains(t, err, "the server hasn't published its trust bundle to spire-system/spire-bundle yet")
	})
}
