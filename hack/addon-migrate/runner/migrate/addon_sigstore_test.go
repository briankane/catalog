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
	discoveryv1 "k8s.io/api/discovery/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
)

// runSigstore runs one of the sigstore addon's checks as its Job runs it, against a cluster holding objs. The shared
// install names the addon's migration objects after its release, policy-controller.
func runSigstore(t *testing.T, phase Phase, objs ...client.Object) (string, error) {
	t.Helper()
	cli := sigstoreCluster(append([]client.Object{migrations(OwnName("policy-controller"), "policy-controller", Format, addonEntries(t, "sigstore"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{
		"namespace": "cosign-system", "installWith": "vela",
		"releaseNamespace": "cosign-system", "release": "policy-controller",
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "policy-controller", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// sigstoreCluster is a fake cluster that reads webhook configurations as the API server does: the kube provider reads
// a cluster-scoped object under the namespace default, which the real client drops for a cluster-scoped kind and the
// fake one keeps.
func sigstoreCluster(objs ...client.Object) client.Client {
	return interceptor.NewClient(fake.NewClientBuilder().WithObjects(objs...).Build(), interceptor.Funcs{
		Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
			switch obj.GetObjectKind().GroupVersionKind().Kind {
			case "MutatingWebhookConfiguration", "ValidatingWebhookConfiguration":
				key.Namespace = ""
			}
			return c.Get(ctx, key, obj, opts...)
		},
	})
}

func sigstoreRelease(namespace, name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": namespace}
}

var sigstoreOurs = map[string]string{"app.oam.dev/name": "addon-sigstore"}

func podWebhook(caBundle string, labels, annotations map[string]string) *admissionv1.ValidatingWebhookConfiguration {
	return &admissionv1.ValidatingWebhookConfiguration{
		ObjectMeta: metav1.ObjectMeta{Name: "policy.sigstore.dev", Labels: labels, Annotations: annotations},
		Webhooks:   []admissionv1.ValidatingWebhook{{Name: "policy.sigstore.dev", ClientConfig: admissionv1.WebhookClientConfig{CABundle: []byte(caBundle)}}},
	}
}

func cipDefaulting(labels, annotations map[string]string) *admissionv1.MutatingWebhookConfiguration {
	return &admissionv1.MutatingWebhookConfiguration{
		ObjectMeta: metav1.ObjectMeta{Name: "defaulting.clusterimagepolicy.sigstore.dev", Labels: labels, Annotations: annotations},
	}
}

// TestSigstoreExistingInstall runs the existing-install guard, ahead of every install.
func TestSigstoreExistingInstall(t *testing.T) {
	t.Run("a cluster with no policy-controller installs", func(t *testing.T) {
		out, err := runSigstore(t, PhaseGuard)
		require.NoError(t, err)
		require.Equal(t, "policy-controller guard: existing-install\n", out)
	})

	t.Run("the addon's own webhooks are no obstacle", func(t *testing.T) {
		rel := sigstoreRelease("cosign-system", "policy-controller")
		_, err := runSigstore(t, PhaseGuard, podWebhook("", sigstoreOurs, rel), cipDefaulting(sigstoreOurs, rel))
		require.NoError(t, err)
	})

	t.Run("the addon's own webhooks installed with Argo CD are no obstacle", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "policy-controller:admissionregistration.k8s.io/ValidatingWebhookConfiguration:cosign-system/policy.sigstore.dev"}
		_, err := runSigstore(t, PhaseGuard, podWebhook("", nil, argo))
		require.NoError(t, err)
	})

	t.Run("a plain helm install of policy-controller in cosign-system is taken over", func(t *testing.T) {
		rel := sigstoreRelease("cosign-system", "policy-controller")
		_, err := runSigstore(t, PhaseGuard, podWebhook("", nil, rel), cipDefaulting(nil, rel))
		require.NoError(t, err)
	})

	t.Run("refuses policy-controller from another release, naming each webhook and the ways out", func(t *testing.T) {
		rel := sigstoreRelease("security", "policy-controller")
		_, err := runSigstore(t, PhaseGuard, podWebhook("", nil, rel), cipDefaulting(nil, rel))
		require.EqualError(t, err, "existing-install refused: this cluster already runs policy-controller that the sigstore addon didn't install: "+
			"mutatingwebhookconfiguration defaulting.clusterimagepolicy.sigstore.dev (Helm release security/policy-controller), "+
			"validatingwebhookconfiguration policy.sigstore.dev (Helm release security/policy-controller). "+
			"Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses a release of another name in cosign-system", func(t *testing.T) {
		_, err := runSigstore(t, PhaseGuard, podWebhook("", nil, sigstoreRelease("cosign-system", "sigstore")))
		require.ErrorContains(t, err, "validatingwebhookconfiguration policy.sigstore.dev (Helm release cosign-system/sigstore)")
	})

	t.Run("refuses policy-controller from the release manifests", func(t *testing.T) {
		_, err := runSigstore(t, PhaseGuard, cipDefaulting(nil, nil))
		require.ErrorContains(t, err, "mutatingwebhookconfiguration defaulting.clusterimagepolicy.sigstore.dev. Nothing was changed")
	})

	t.Run("an Argo CD Application of another name is not the addon's", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "security:admissionregistration.k8s.io/ValidatingWebhookConfiguration:cosign-system/policy.sigstore.dev"}
		_, err := runSigstore(t, PhaseGuard, podWebhook("", nil, argo))
		require.ErrorContains(t, err, "validatingwebhookconfiguration policy.sigstore.dev. Nothing was changed")
	})

	t.Run("looks only at policy-controller's webhooks", func(t *testing.T) {
		other := &admissionv1.ValidatingWebhookConfiguration{ObjectMeta: metav1.ObjectMeta{Name: "kyverno-resource-validating-webhook-cfg"}}
		_, err := runSigstore(t, PhaseGuard, other)
		require.NoError(t, err)
	})
}

func webhookDeployment(replicas, ready int32) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: "policy-controller-webhook", Namespace: "cosign-system"},
		Spec:       appsv1.DeploymentSpec{Replicas: &replicas},
		Status:     appsv1.DeploymentStatus{ReadyReplicas: ready},
	}
}

func webhookEndpoints(service string, ready bool) *discoveryv1.EndpointSlice {
	return &discoveryv1.EndpointSlice{
		ObjectMeta:  metav1.ObjectMeta{Name: service + "-abc12", Namespace: "cosign-system", Labels: map[string]string{"kubernetes.io/service-name": service}},
		AddressType: discoveryv1.AddressTypeIPv4,
		Endpoints:   []discoveryv1.Endpoint{{Addresses: []string{"10.42.0.9"}, Conditions: discoveryv1.EndpointConditions{Ready: &ready}}},
	}
}

// TestSigstoreAdmissionReady runs the admission-ready verify, after every deploy.
func TestSigstoreAdmissionReady(t *testing.T) {
	t.Run("passes once every replica is ready, the Service has an endpoint and the webhook has its CA", func(t *testing.T) {
		out, err := runSigstore(t, PhaseVerify, webhookDeployment(2, 2), webhookEndpoints("webhook", true), podWebhook("ca", nil, nil))
		require.NoError(t, err)
		require.Equal(t, "policy-controller verify: admission-ready\n", out)
	})

	t.Run("waits for a Deployment that isn't there", func(t *testing.T) {
		_, err := runSigstore(t, PhaseVerify, webhookEndpoints("webhook", true), podWebhook("ca", nil, nil))
		require.ErrorContains(t, err, "policy-controller isn't answering admission yet, no webhook Deployment yet:")
	})

	t.Run("waits for every replica", func(t *testing.T) {
		_, err := runSigstore(t, PhaseVerify, webhookDeployment(2, 1), webhookEndpoints("webhook", true), podWebhook("ca", nil, nil))
		require.ErrorContains(t, err, "webhook 1 of 2 ready: kubectl -n cosign-system logs deployment/policy-controller-webhook: waiting for it")
	})

	t.Run("waits for a ready endpoint of the webhook Service", func(t *testing.T) {
		_, err := runSigstore(t, PhaseVerify, webhookDeployment(1, 1), webhookEndpoints("webhook", false), webhookEndpoints("other", true), podWebhook("ca", nil, nil))
		require.ErrorContains(t, err, "the webhook Service has no ready endpoint")
	})

	t.Run("waits for the controller to write its CA", func(t *testing.T) {
		_, err := runSigstore(t, PhaseVerify, webhookDeployment(1, 1), webhookEndpoints("webhook", true), podWebhook("", nil, nil))
		require.ErrorContains(t, err, "the controller hasn't written its CA into the policy.sigstore.dev webhook yet")
	})

	t.Run("waits for a pod webhook that isn't there", func(t *testing.T) {
		_, err := runSigstore(t, PhaseVerify, webhookDeployment(1, 1), webhookEndpoints("webhook", true))
		require.ErrorContains(t, err, "no pod webhook yet:")
	})
}
