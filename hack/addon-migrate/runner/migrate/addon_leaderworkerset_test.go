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
	admissionv1 "k8s.io/api/admissionregistration/v1"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

// The leaderworkerset addon names its objects after its release, lws.
const lwsName = "lws"

var lwsCRDs = []string{
	"disaggregatedsetrolescalers.disaggregatedset.x-k8s.io",
	"disaggregatedsets.disaggregatedset.x-k8s.io",
	"leaderworkersets.leaderworkerset.x-k8s.io",
}

var lwsWebhooks = []interface{}{
	map[string]interface{}{"kind": "MutatingWebhookConfiguration", "name": "lws-mutating-webhook-configuration"},
	map[string]interface{}{"kind": "ValidatingWebhookConfiguration", "name": "lws-validating-webhook-configuration"},
}

// runLWS runs one of the leaderworkerset addon's checks as its Job runs it, with the context its template gives,
// against a cluster holding objs.
func runLWS(t *testing.T, phase Phase, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName(lwsName), lwsName, Format, addonEntries(t, "leaderworkerset"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	crds := []interface{}{}
	for _, c := range lwsCRDs {
		crds = append(crds, c)
	}
	c := map[string]interface{}{
		"namespace": "lws-system", "installWith": "vela", "controllerNamespace": "lws-system", "release": lwsName,
		"controllerName": "lws-controller-manager", "crds": crds, "webhooks": lwsWebhooks,
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: lwsName, Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func lwsController(namespace, name, image string, labels, annotations map[string]string, replicas, ready int32) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels, Annotations: annotations},
		Spec: appsv1.DeploymentSpec{Replicas: &replicas, Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "manager", Image: image}},
		}}},
		Status: appsv1.DeploymentStatus{ReadyReplicas: ready},
	}
}

// clusterScoped is where the fake client keeps a cluster-scoped object the kube provider reads: the provider reads
// one in namespace default, which the API server ignores and the fake client, knowing no scope, doesn't.
const clusterScoped = "default"

const lwsImage = "registry.k8s.io/lws/lws:v1.1.0"

var lwsRelease = map[string]string{"meta.helm.sh/release-name": lwsName}

// TestLeaderWorkerSetExistingInstall runs the existing-install guard, ahead of every install.
func TestLeaderWorkerSetExistingInstall(t *testing.T) {
	t.Run("a cluster with no LeaderWorkerSet installs", func(t *testing.T) {
		out, err := runLWS(t, PhaseGuard)
		require.NoError(t, err)
		require.Equal(t, "lws guard: existing-install\n", out)
	})

	t.Run("the addon's own controller is no obstacle, under any release or none", func(t *testing.T) {
		ours := map[string]string{"app.oam.dev/name": "addon-leaderworkerset"}
		for _, a := range []map[string]string{lwsRelease, nil, {"meta.helm.sh/release-name": "other"}} {
			_, err := runLWS(t, PhaseGuard, lwsController("lws-system", "lws-controller-manager", lwsImage, ours, a, 1, 1))
			require.NoError(t, err)
		}
	})

	t.Run("a plain helm install of the lws release in lws-system is taken over", func(t *testing.T) {
		_, err := runLWS(t, PhaseGuard, lwsController("lws-system", "lws-controller-manager", lwsImage, nil, lwsRelease, 1, 1))
		require.NoError(t, err)
	})

	t.Run("refuses a controller from LeaderWorkerSet's manifests, naming it and the ways out", func(t *testing.T) {
		_, err := runLWS(t, PhaseGuard, lwsController("lws-system", "lws-controller-manager", lwsImage, nil, nil, 1, 1))
		require.EqualError(t, err, "existing-install refused: this cluster already runs a LeaderWorkerSet controller that the leaderworkerset addon can't take over: "+
			"Deployment lws-system/lws-controller-manager. Nothing was changed. "+
			"Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses another release's controller, saying which", func(t *testing.T) {
		_, err := runLWS(t, PhaseGuard, lwsController("lws-system", "lws-controller-manager", lwsImage, nil, map[string]string{"meta.helm.sh/release-name": "workloads"}, 1, 1))
		require.ErrorContains(t, err, "Deployment lws-system/lws-controller-manager (Helm release workloads).")
	})

	t.Run("refuses the lws release in another namespace", func(t *testing.T) {
		_, err := runLWS(t, PhaseGuard, lwsController("lws", "lws-controller-manager", lwsImage, nil, lwsRelease, 1, 1))
		require.ErrorContains(t, err, "Deployment lws/lws-controller-manager (Helm release lws).")
	})

	t.Run("finds a controller under any name, from a mirror or by digest", func(t *testing.T) {
		_, err := runLWS(t, PhaseGuard, lwsController("ml", "groups", "mirror.example.com/lws/lws@sha256:0123", nil, nil, 1, 1))
		require.ErrorContains(t, err, "Deployment ml/groups.")
	})

	t.Run("looks only at LeaderWorkerSet's image", func(t *testing.T) {
		other := lwsController("kueue-system", "kueue-controller-manager", "registry.k8s.io/kueue/kueue:v0.21.2", nil, nil, 1, 1)
		alike := lwsController("tools", "lws-exporter", "example.com/lws/lws-exporter:1.0", nil, nil, 1, 1)
		_, err := runLWS(t, PhaseGuard, other, alike)
		require.NoError(t, err)
	})
}

func lwsCRD(name string, established bool) *unstructured.Unstructured {
	status := "False"
	if established {
		status = "True"
	}
	u := &unstructured.Unstructured{Object: map[string]interface{}{
		"apiVersion": "apiextensions.k8s.io/v1", "kind": "CustomResourceDefinition",
		"metadata": map[string]interface{}{"name": name, "namespace": clusterScoped},
		"status":   map[string]interface{}{"conditions": []interface{}{map[string]interface{}{"type": "Established", "status": status}}},
	}}
	return u
}

func lwsMutating(ca string) *admissionv1.MutatingWebhookConfiguration {
	return &admissionv1.MutatingWebhookConfiguration{
		ObjectMeta: metav1.ObjectMeta{Name: "lws-mutating-webhook-configuration", Namespace: clusterScoped},
		Webhooks: []admissionv1.MutatingWebhook{
			{Name: "mleaderworkerset.kb.io", ClientConfig: admissionv1.WebhookClientConfig{CABundle: []byte(ca)}},
			{Name: "mpod.kb.io", ClientConfig: admissionv1.WebhookClientConfig{CABundle: []byte(ca)}},
		},
	}
}

func lwsValidating(cas ...string) *admissionv1.ValidatingWebhookConfiguration {
	w := &admissionv1.ValidatingWebhookConfiguration{ObjectMeta: metav1.ObjectMeta{Name: "lws-validating-webhook-configuration", Namespace: clusterScoped}}
	for _, ca := range cas {
		w.Webhooks = append(w.Webhooks, admissionv1.ValidatingWebhook{Name: "v.kb.io", ClientConfig: admissionv1.WebhookClientConfig{CABundle: []byte(ca)}})
	}
	return w
}

// lwsReady is everything lws-ready waits for, ready; a case swaps one piece out.
func lwsReady(swap ...client.Object) []client.Object {
	objs := map[string]client.Object{
		"deploy": lwsController("lws-system", "lws-controller-manager", lwsImage, nil, nil, 2, 2),
		"mut":    lwsMutating("CA"),
		"val":    lwsValidating("CA", "CA", "CA"),
	}
	for _, c := range lwsCRDs {
		objs[c] = lwsCRD(c, true)
	}
	for _, o := range swap {
		switch v := o.(type) {
		case *appsv1.Deployment:
			objs["deploy"] = v
		case *admissionv1.MutatingWebhookConfiguration:
			objs["mut"] = v
		case *admissionv1.ValidatingWebhookConfiguration:
			objs["val"] = v
		case *unstructured.Unstructured:
			objs[v.GetName()] = v
		}
	}
	out := []client.Object{}
	for _, o := range objs {
		if o != nil {
			out = append(out, o)
		}
	}
	return out
}

// TestLeaderWorkerSetReady runs the lws-ready verify, after every deploy.
func TestLeaderWorkerSetReady(t *testing.T) {
	t.Run("passes once the controller, the CRDs and the webhooks are ready", func(t *testing.T) {
		_, err := runLWS(t, PhaseVerify, lwsReady()...)
		require.NoError(t, err)
	})

	t.Run("waits for a controller that isn't there yet", func(t *testing.T) {
		objs := []client.Object{}
		for _, o := range lwsReady() {
			if _, ok := o.(*appsv1.Deployment); !ok {
				objs = append(objs, o)
			}
		}
		_, err := runLWS(t, PhaseVerify, objs...)
		require.ErrorContains(t, err, "LeaderWorkerSet isn't ready yet, no controller yet (")
	})

	t.Run("waits for a controller short of its replicas, saying where to look", func(t *testing.T) {
		_, err := runLWS(t, PhaseVerify, lwsReady(lwsController("lws-system", "lws-controller-manager", lwsImage, nil, nil, 2, 1))...)
		require.ErrorContains(t, err, "LeaderWorkerSet isn't ready yet, controller 1 of 2 ready: kubectl -n lws-system describe deployment lws-controller-manager: waiting for it")
	})

	t.Run("waits for a CRD not yet established", func(t *testing.T) {
		_, err := runLWS(t, PhaseVerify, lwsReady(lwsCRD("disaggregatedsets.disaggregatedset.x-k8s.io", false))...)
		require.ErrorContains(t, err, "CRD disaggregatedsets.disaggregatedset.x-k8s.io not established yet")
	})

	t.Run("waits for a webhook still without its CA", func(t *testing.T) {
		_, err := runLWS(t, PhaseVerify, lwsReady(lwsMutating(""))...)
		require.ErrorContains(t, err, "webhook configuration lws-mutating-webhook-configuration has no CA yet")
	})

	t.Run("one webhook of several without its CA is enough to wait", func(t *testing.T) {
		_, err := runLWS(t, PhaseVerify, lwsReady(lwsValidating("CA", "", "CA"))...)
		require.ErrorContains(t, err, "webhook configuration lws-validating-webhook-configuration has no CA yet")
	})

	t.Run("a webhook configuration with no webhooks isn't ready", func(t *testing.T) {
		_, err := runLWS(t, PhaseVerify, lwsReady(lwsValidating())...)
		require.ErrorContains(t, err, "webhook configuration lws-validating-webhook-configuration has no CA yet")
	})
}
