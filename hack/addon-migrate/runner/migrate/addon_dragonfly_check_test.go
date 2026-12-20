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
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

// runDragonfly runs one of the dragonfly addon's checks as its Job runs it, against a cluster holding objs.
func runDragonfly(t *testing.T, phase Phase, managed bool, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fake.NewClientBuilder().WithObjects(append([]client.Object{migrations(OwnName("dragonfly"), "dragonfly", Format, addonEntries(t, "dragonfly"))}, objs...)...).Build()
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{
		"namespace": "dragonfly-system", "installWith": "vela",
		"releaseNamespace": "dragonfly-system", "release": "dragonfly", "managed": managed,
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "dragonfly", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func dfMeta(name, namespace string, labels, annotations map[string]string) metav1.ObjectMeta {
	return metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels, Annotations: annotations}
}

func dfPod(image string) corev1.PodTemplateSpec {
	return corev1.PodTemplateSpec{Spec: corev1.PodSpec{Containers: []corev1.Container{{Name: "c", Image: image}}}}
}

func dfClient(namespace string, labels, annotations map[string]string) *appsv1.DaemonSet {
	return &appsv1.DaemonSet{ObjectMeta: dfMeta("dragonfly-client", namespace, labels, annotations),
		Spec: appsv1.DaemonSetSpec{Template: dfPod("docker.io/dragonflyoss/client:v1.5.16")}}
}

func dfScheduler(namespace string, labels, annotations map[string]string) *appsv1.StatefulSet {
	return &appsv1.StatefulSet{ObjectMeta: dfMeta("dragonfly-scheduler", namespace, labels, annotations),
		Spec: appsv1.StatefulSetSpec{Template: dfPod("dragonflyoss/scheduler:v2.5.5")}}
}

func dfManager(namespace string, labels, annotations map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{ObjectMeta: dfMeta("dragonfly-manager", namespace, labels, annotations),
		Spec: appsv1.DeploymentSpec{Template: dfPod("registry.example.com/dragonflyoss/manager:v2.5.5")}}
}

func dfRelease(namespace, name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": namespace}
}

var dfOurs = map[string]string{"app.oam.dev/name": "addon-dragonfly"}

// TestDragonflyExistingInstall runs the existing-install guard, ahead of every install.
func TestDragonflyExistingInstall(t *testing.T) {
	t.Run("a cluster with no Dragonfly installs", func(t *testing.T) {
		out, err := runDragonfly(t, PhaseGuard, true)
		require.NoError(t, err)
		require.Equal(t, "dragonfly guard: existing-install\n", out)
	})

	t.Run("the addon's own Dragonfly is no obstacle", func(t *testing.T) {
		rel := dfRelease("dragonfly-system", "dragonfly")
		_, err := runDragonfly(t, PhaseGuard, true, dfClient("dragonfly-system", dfOurs, rel), dfScheduler("dragonfly-system", dfOurs, rel), dfManager("dragonfly-system", dfOurs, rel))
		require.NoError(t, err)
	})

	t.Run("the addon's own Dragonfly installed with Argo CD is no obstacle", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "dragonfly:apps/DaemonSet:dragonfly-system/dragonfly-client"}
		_, err := runDragonfly(t, PhaseGuard, true, dfClient("dragonfly-system", nil, argo))
		require.NoError(t, err)
	})

	t.Run("a plain helm install of the dragonfly release in dragonfly-system is taken over", func(t *testing.T) {
		rel := dfRelease("dragonfly-system", "dragonfly")
		_, err := runDragonfly(t, PhaseGuard, true, dfClient("dragonfly-system", nil, rel), dfScheduler("dragonfly-system", nil, rel))
		require.NoError(t, err)
	})

	t.Run("refuses Dragonfly from another release, naming each object and the way out", func(t *testing.T) {
		rel := dfRelease("p2p", "dragonfly")
		_, err := runDragonfly(t, PhaseGuard, true, dfClient("p2p", nil, rel), dfScheduler("p2p", nil, rel))
		require.EqualError(t, err, "existing-install refused: this cluster already runs Dragonfly that the dragonfly addon didn't install: "+
			"daemonset p2p/dragonfly-client (Helm release p2p/dragonfly), statefulset p2p/dragonfly-scheduler (Helm release p2p/dragonfly). "+
			"Nothing was changed. Remove it first, or install it as the Helm release dragonfly in dragonfly-system for the addon to take over")
	})

	t.Run("refuses a release of another name in dragonfly-system", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseGuard, true, dfClient("dragonfly-system", nil, dfRelease("dragonfly-system", "p2p")))
		require.ErrorContains(t, err, "daemonset dragonfly-system/dragonfly-client (Helm release dragonfly-system/p2p)")
	})

	t.Run("refuses Dragonfly from manifests, by its images under any registry", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseGuard, true, dfManager("d7y", nil, nil))
		require.ErrorContains(t, err, "deployment d7y/dragonfly-manager. Nothing was changed")
	})

	t.Run("an Argo CD Application of another name is not the addon's", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "p2p:apps/DaemonSet:dragonfly-system/dragonfly-client"}
		_, err := runDragonfly(t, PhaseGuard, true, dfClient("dragonfly-system", nil, argo))
		require.ErrorContains(t, err, "daemonset dragonfly-system/dragonfly-client")
	})

	t.Run("looks only at Dragonfly's images", func(t *testing.T) {
		other := &appsv1.DaemonSet{ObjectMeta: dfMeta("dragonfly-client", "x", nil, nil), Spec: appsv1.DaemonSetSpec{Template: dfPod("docker.dragonflydb.io/dragonflydb/dragonfly:v1.25")}}
		_, err := runDragonfly(t, PhaseGuard, true, other)
		require.NoError(t, err)
	})
}

func dfReadySet(name string, replicas, ready int32) *appsv1.StatefulSet {
	return &appsv1.StatefulSet{ObjectMeta: dfMeta(name, "dragonfly-system", nil, nil),
		Spec: appsv1.StatefulSetSpec{Replicas: &replicas}, Status: appsv1.StatefulSetStatus{ReadyReplicas: ready}}
}

func dfReadyManager(replicas, ready int32) *appsv1.Deployment {
	return &appsv1.Deployment{ObjectMeta: dfMeta("dragonfly-manager", "dragonfly-system", nil, nil),
		Spec: appsv1.DeploymentSpec{Replicas: &replicas}, Status: appsv1.DeploymentStatus{ReadyReplicas: ready}}
}

func dfReadyClients(desired, ready int32) *appsv1.DaemonSet {
	return &appsv1.DaemonSet{ObjectMeta: dfMeta("dragonfly-client", "dragonfly-system", nil, nil),
		Status: appsv1.DaemonSetStatus{DesiredNumberScheduled: desired, NumberReady: ready}}
}

func dfStuckPod(name, node string) *corev1.Pod {
	return &corev1.Pod{ObjectMeta: dfMeta(name, "dragonfly-system", map[string]string{"component": "client"}, nil),
		Spec:   corev1.PodSpec{NodeName: node},
		Status: corev1.PodStatus{InitContainerStatuses: []corev1.ContainerStatus{{Name: "dfinit", Ready: false}}}}
}

// TestDragonflyPeersReady runs the peers-ready verify, after every deploy.
func TestDragonflyPeersReady(t *testing.T) {
	ready := func() []client.Object {
		return []client.Object{dfReadySet("dragonfly-scheduler", 1, 1), dfReadySet("dragonfly-seed-client", 1, 1), dfReadyClients(3, 3)}
	}

	t.Run("passes once every peer and the manager are ready", func(t *testing.T) {
		out, err := runDragonfly(t, PhaseVerify, true, append(ready(), dfReadyManager(1, 1))...)
		require.NoError(t, err)
		require.Equal(t, "dragonfly verify: peers-ready\n", out)
	})

	t.Run("p2p needs no manager", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, false, ready()...)
		require.NoError(t, err)
	})

	t.Run("waits for the manager in managed mode", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, true, append(ready(), dfReadyManager(1, 0))...)
		require.ErrorContains(t, err, "Dragonfly isn't ready yet, manager 0 of 1 ready, waiting for its database and cache: kubectl -n dragonfly-system logs deployment/dragonfly-manager: waiting for it")
	})

	t.Run("waits for a client that isn't there", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, false, dfReadySet("dragonfly-scheduler", 1, 1), dfReadySet("dragonfly-seed-client", 1, 1))
		require.ErrorContains(t, err, "Dragonfly isn't ready yet, no client yet:")
	})

	t.Run("waits for every scheduler replica", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, false, dfReadySet("dragonfly-scheduler", 3, 2), dfReadySet("dragonfly-seed-client", 1, 1), dfReadyClients(1, 1))
		require.ErrorContains(t, err, "scheduler 2 of 3 ready: kubectl -n dragonfly-system logs statefulset/dragonfly-scheduler")
	})

	t.Run("waits for the seed peers", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, false, dfReadySet("dragonfly-scheduler", 1, 1), dfReadySet("dragonfly-seed-client", 2, 1), dfReadyClients(1, 1))
		require.ErrorContains(t, err, "seed peers 1 of 2 ready: kubectl -n dragonfly-system logs statefulset/dragonfly-seed-client")
	})

	t.Run("names a client scheduled nowhere", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, false, dfReadySet("dragonfly-scheduler", 1, 1), dfReadySet("dragonfly-seed-client", 1, 1), dfReadyClients(0, 0))
		require.ErrorContains(t, err, "the client is scheduled on no node: check nodeTolerations")
	})

	t.Run("names the node whose client is stuck in dfinit, and how to read why", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, false, dfReadySet("dragonfly-scheduler", 1, 1), dfReadySet("dragonfly-seed-client", 1, 1), dfReadyClients(3, 2), dfStuckPod("dragonfly-client-abc", "node-2"))
		require.ErrorContains(t, err, "the client isn't running on node-2 (in dfinit: kubectl -n dragonfly-system logs dragonfly-client-abc -c dfinit)")
	})

	t.Run("waits for a client on every node", func(t *testing.T) {
		_, err := runDragonfly(t, PhaseVerify, false, dfReadySet("dragonfly-scheduler", 1, 1), dfReadySet("dragonfly-seed-client", 1, 1), dfReadyClients(3, 1))
		require.ErrorContains(t, err, "the client is ready on 1 of 3 nodes")
	})
}
