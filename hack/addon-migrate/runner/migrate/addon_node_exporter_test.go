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

// daemonSet is a DaemonSet of one container, on the host network or not, with the ports given.
func daemonSet(namespace, name string, host bool, labels map[string]string, ports ...corev1.ContainerPort) *appsv1.DaemonSet {
	return &appsv1.DaemonSet{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels},
		Spec: appsv1.DaemonSetSpec{
			Selector: &metav1.LabelSelector{MatchLabels: map[string]string{"app": name}},
			Template: corev1.PodTemplateSpec{
				ObjectMeta: metav1.ObjectMeta{Labels: map[string]string{"app": name}},
				Spec: corev1.PodSpec{
					HostNetwork: host,
					Containers:  []corev1.Container{{Name: "node-exporter", Image: "quay.io/prometheus/node-exporter:v1.13.1", Ports: ports}},
				},
			},
		},
	}
}

// The prometheus addon's bundled exporter: kube-prometheus-stack's subchart on the host network.
var bundledExporter = daemonSet("monitoring", "prometheus-prometheus-node-exporter", true, nil, corev1.ContainerPort{Name: "http-metrics", ContainerPort: 9100})

// TestNodeExporterPortCheck runs node-exporter's port-check guard as its guard Job runs it, against a cluster holding
// the DaemonSets given.
func TestNodeExporterPortCheck(t *testing.T) {
	run := func(port int, objs ...client.Object) (string, error) {
		cli := fakeClient(append([]client.Object{migrations(OwnName("node-exporter"), "node-exporter", Format, addonEntries(t, "node-exporter"))}, objs...)...)
		singleton.KubeClient.Set(cli)
		out := &bytes.Buffer{}
		err := Run(context.Background(), cli, Options{
			Namespace: "vela-system", Addon: "node-exporter", Phase: PhaseGuard,
			Context: map[string]interface{}{"namespace": "o11y-system", "installWith": "vela", "port": port},
			Timeout: 20 * time.Second, Out: out,
		})
		return out.String(), err
	}

	t.Run("nothing on the port, so the install goes ahead", func(t *testing.T) {
		out, err := run(9100)
		require.NoError(t, err)
		require.Equal(t, "node-exporter guard: port-check\n", out)
	})

	t.Run("refuses beside the prometheus addon's bundled node exporter, naming it and the ways out", func(t *testing.T) {
		_, err := run(9100, bundledExporter)
		require.EqualError(t, err, "port-check refused: this cluster already runs a DaemonSet on host port 9100: monitoring/prometheus-prometheus-node-exporter. "+
			"Nothing was changed. If it is the prometheus addon's node exporter, turn nodeExporter off on the prometheus addon here; "+
			"or leave this cluster out of clusters, or set port to one that's free")
	})

	t.Run("another port is free beside it", func(t *testing.T) {
		_, err := run(9101, bundledExporter)
		require.NoError(t, err)
	})

	t.Run("a hostPort on the pod network takes the port too", func(t *testing.T) {
		_, err := run(9100, daemonSet("monitoring", "agent", false, nil, corev1.ContainerPort{ContainerPort: 8080, HostPort: 9100}))
		require.ErrorContains(t, err, "host port 9100: monitoring/agent.")
	})

	t.Run("the addon's own release is no obstacle", func(t *testing.T) {
		_, err := run(9100, daemonSet("o11y-system", "node-exporter", true, nil, corev1.ContainerPort{ContainerPort: 9100}))
		require.NoError(t, err)
	})

	t.Run("the addon's own, in the namespace it's moving from, is no obstacle either", func(t *testing.T) {
		_, err := run(9100, daemonSet("monitoring", "node-exporter", true, map[string]string{"app.oam.dev/name": "addon-node-exporter"}, corev1.ContainerPort{ContainerPort: 9100}))
		require.NoError(t, err)
	})

	t.Run("0.3.0's exporter, on the pod network, takes no node port", func(t *testing.T) {
		_, err := run(9100, daemonSet("o11y-system", "node-exporter", false, nil, corev1.ContainerPort{ContainerPort: 9100}))
		require.NoError(t, err)
	})

	t.Run("another's container port on the pod network takes no node port", func(t *testing.T) {
		_, err := run(9100, daemonSet("monitoring", "app", false, nil, corev1.ContainerPort{ContainerPort: 9100}))
		require.NoError(t, err)
	})

	t.Run("lists every namespace's DaemonSets, not only its own", func(t *testing.T) {
		_, err := run(9100, daemonSet("o11y-system", "node-exporter", true, nil, corev1.ContainerPort{ContainerPort: 9100}), bundledExporter,
			daemonSet("kube-system", "other", true, nil, corev1.ContainerPort{ContainerPort: 9100}))
		require.ErrorContains(t, err, "host port 9100: kube-system/other, monitoring/prometheus-prometheus-node-exporter.")
	})
}
