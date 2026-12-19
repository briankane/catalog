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
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

// runSnapshotController runs the snapshot-controller addon's guard as its Job runs it, against a cluster holding objs.
func runSnapshotController(t *testing.T, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName("snapshot-controller"), "snapshot-controller", Format, addonEntries(t, "snapshot-controller"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "snapshot-controller", Phase: PhaseGuard,
		Context: map[string]interface{}{"namespace": "kube-system", "installWith": "vela", "controllerNamespace": "kube-system", "controllerName": "snapshot-controller"},
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func deploymentOf(namespace, name string, images ...string) *appsv1.Deployment {
	d := &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace}}
	for i, img := range images {
		d.Spec.Template.Spec.Containers = append(d.Spec.Template.Spec.Containers, corev1.Container{Name: "c" + string(rune('a'+i)), Image: img})
	}
	return d
}

// TestSnapshotControllerExistingController runs the existing-controller guard, ahead of every install.
func TestSnapshotControllerExistingController(t *testing.T) {
	t.Run("a cluster with no snapshot controller installs", func(t *testing.T) {
		out, err := runSnapshotController(t, deploymentOf("default", "web", "nginx:1.27"))
		require.NoError(t, err)
		require.Equal(t, "snapshot-controller guard: existing-controller\n", out)
	})

	t.Run("the addon's own controller is no obstacle", func(t *testing.T) {
		_, err := runSnapshotController(t, deploymentOf("kube-system", "snapshot-controller", "registry.k8s.io/sig-storage/snapshot-controller:v8.4.0"))
		require.NoError(t, err)
	})

	t.Run("refuses another controller under any name, naming it and the ways out", func(t *testing.T) {
		_, err := runSnapshotController(t, deploymentOf("kube-system", "rke2-snapshot-controller", "rancher/hardened-csi-snapshotter:v8.2.0", "registry.k8s.io/sig-storage/snapshot-controller:v8.2.0"))
		require.EqualError(t, err, "existing-controller refused: this cluster already runs a snapshot controller that the snapshot-controller addon didn't install: "+
			"Deployment kube-system/rke2-snapshot-controller. A cluster must run one. Nothing was changed. "+
			"Keep the one you have and enable the storage addon with snapshotController=existing, or remove it first")
	})

	t.Run("refuses one pinned by digest", func(t *testing.T) {
		_, err := runSnapshotController(t, deploymentOf("storage", "snapshot-controller", "mirror.example.com/sig-storage/snapshot-controller@sha256:0123"))
		require.ErrorContains(t, err, "Deployment storage/snapshot-controller.")
	})

	t.Run("leaves a CSI driver's snapshotter sidecar alone", func(t *testing.T) {
		_, err := runSnapshotController(t, deploymentOf("rook-ceph", "rbd-ctrlplugin", "registry.k8s.io/sig-storage/csi-snapshotter:v8.2.0"))
		require.NoError(t, err)
	})
}
