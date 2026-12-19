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
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

// runRookCeph runs one of the rook-ceph addon's checks as its Job runs it, against a cluster holding objs.
func runRookCeph(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName("rook-ceph"), "rook-ceph", Format, addonEntries(t, "rook-ceph"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "rook-ceph", "installWith": "vela", "operatorNamespace": "rook-ceph"}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "rook-ceph", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func rookOperator(namespace string, labels, annotations map[string]string) *appsv1.Deployment {
	l := map[string]string{"app": "rook-ceph-operator"}
	for k, v := range labels {
		l[k] = v
	}
	return &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: "rook-ceph-operator", Namespace: namespace, Labels: l, Annotations: annotations}}
}

var rookRelease = map[string]string{"meta.helm.sh/release-name": "rook-ceph"}

// TestRookCephExistingInstall runs the existing-install guard, ahead of every install.
func TestRookCephExistingInstall(t *testing.T) {
	t.Run("a cluster with no Rook installs", func(t *testing.T) {
		out, err := runRookCeph(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Equal(t, "rook-ceph guard: existing-install\n", out)
	})

	t.Run("the addon's own operator is no obstacle", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseGuard, nil, rookOperator("rook-ceph", map[string]string{"app.oam.dev/name": "addon-rook-ceph"}, rookRelease))
		require.NoError(t, err)
	})

	t.Run("the addon's own operator under another release or none is no obstacle", func(t *testing.T) {
		ours := map[string]string{"app.oam.dev/name": "addon-rook-ceph"}
		_, err := runRookCeph(t, PhaseGuard, nil, rookOperator("rook-ceph", ours, nil))
		require.NoError(t, err)
		_, err = runRookCeph(t, PhaseGuard, nil, rookOperator("rook-ceph", ours, map[string]string{"meta.helm.sh/release-name": "storage"}))
		require.NoError(t, err)
	})

	t.Run("a plain helm install of the rook-ceph release in rook-ceph is taken over", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseGuard, nil, rookOperator("rook-ceph", nil, rookRelease))
		require.NoError(t, err)
	})

	t.Run("refuses an operator from manifests, naming it and the ways out", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseGuard, nil, rookOperator("rook-ceph", nil, nil))
		require.EqualError(t, err, "existing-install refused: this cluster already runs a Rook operator that the rook-ceph addon can't take over: "+
			"Deployment rook-ceph/rook-ceph-operator. Nothing was changed. "+
			"Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses another release's operator, saying which", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseGuard, nil, rookOperator("rook-ceph", nil, map[string]string{"meta.helm.sh/release-name": "storage"}))
		require.ErrorContains(t, err, "Deployment rook-ceph/rook-ceph-operator (Helm release storage).")
	})

	t.Run("refuses the rook-ceph release in another namespace", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseGuard, nil, rookOperator("storage", nil, rookRelease))
		require.ErrorContains(t, err, "Deployment storage/rook-ceph-operator (Helm release rook-ceph).")
	})

	t.Run("looks only at Rook's operator", func(t *testing.T) {
		other := &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: "rook-ceph-operator", Namespace: "elsewhere", Labels: map[string]string{"app": "something-else"}}}
		_, err := runRookCeph(t, PhaseGuard, nil, other)
		require.NoError(t, err)
	})
}

func ctrlPlugin(driver string, replicas, ready int32) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: driver + "-ctrlplugin", Namespace: "rook-ceph"},
		Spec:       appsv1.DeploymentSpec{Replicas: &replicas},
		Status:     appsv1.DeploymentStatus{ReadyReplicas: ready},
	}
}

func nodePlugin(driver string, desired, ready int32) *appsv1.DaemonSet {
	return &appsv1.DaemonSet{
		ObjectMeta: metav1.ObjectMeta{Name: driver + "-nodeplugin", Namespace: "rook-ceph"},
		Status:     appsv1.DaemonSetStatus{DesiredNumberScheduled: desired, NumberReady: ready},
	}
}

const (
	rbd    = "rook-ceph.rbd.csi.ceph.com"
	cephfs = "rook-ceph.cephfs.csi.ceph.com"
)

// TestRookCephCSIReady runs the csi-ready verify, after every deploy.
func TestRookCephCSIReady(t *testing.T) {
	both := map[string]interface{}{"drivers": []interface{}{rbd, cephfs}}

	t.Run("passes once every driver's controller and node plugin are ready", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseVerify, both, ctrlPlugin(rbd, 2, 2), nodePlugin(rbd, 3, 3), ctrlPlugin(cephfs, 2, 2), nodePlugin(cephfs, 3, 3))
		require.NoError(t, err)
	})

	t.Run("reads only the drivers named", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseVerify, map[string]interface{}{"drivers": []interface{}{cephfs}}, ctrlPlugin(cephfs, 1, 1), nodePlugin(cephfs, 1, 1))
		require.NoError(t, err)
	})

	t.Run("waits for a driver the CSI operator hasn't made yet", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseVerify, both, ctrlPlugin(rbd, 2, 2), nodePlugin(rbd, 3, 3))
		require.ErrorContains(t, err, "1 of 2 CSI drivers aren't ready yet, first "+cephfs+" (no controller yet: ")
	})

	t.Run("waits for a controller short of its replicas", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseVerify, both, ctrlPlugin(rbd, 2, 1), nodePlugin(rbd, 3, 3), ctrlPlugin(cephfs, 2, 2), nodePlugin(cephfs, 3, 3))
		require.ErrorContains(t, err, "1 of 2 CSI drivers aren't ready yet, first "+rbd+" (controller 1 of 2 ready): waiting for them")
	})

	t.Run("says a node plugin on no node is about taints", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseVerify, both, ctrlPlugin(rbd, 2, 2), nodePlugin(rbd, 0, 0), ctrlPlugin(cephfs, 2, 2), nodePlugin(cephfs, 3, 3))
		require.ErrorContains(t, err, rbd+" (node plugin scheduled on no node: check its tolerations (nodePluginTolerations) against the nodes' taints)")
	})

	t.Run("waits for a node plugin not ready everywhere, saying where to look", func(t *testing.T) {
		_, err := runRookCeph(t, PhaseVerify, both, ctrlPlugin(rbd, 2, 2), nodePlugin(rbd, 3, 2), ctrlPlugin(cephfs, 2, 2), nodePlugin(cephfs, 3, 3))
		require.ErrorContains(t, err, rbd+" (node plugin ready on 2 of 3 nodes: kubectl -n rook-ceph describe daemonset "+rbd+"-nodeplugin)")
	})
}
