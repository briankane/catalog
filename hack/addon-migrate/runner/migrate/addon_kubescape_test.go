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
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
)

const kubescapeAPIService = "v1beta1.spdx.softwarecomposition.kubescape.io"

// kubescapeCluster is a fake cluster that reads an APIService as the API server does: the kube provider reads a
// cluster-scoped object under the namespace default, which the real client drops for a cluster-scoped kind and the
// fake one keeps.
func kubescapeCluster(objs ...client.Object) client.Client {
	return interceptor.NewClient(fake.NewClientBuilder().WithObjects(objs...).Build(), interceptor.Funcs{
		Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
			if obj.GetObjectKind().GroupVersionKind().Kind == "APIService" {
				key.Namespace = ""
			}
			return c.Get(ctx, key, obj, opts...)
		},
	})
}

// runKubescape runs one of the kubescape addon's checks as its Job runs it, against a cluster holding objs.
func runKubescape(t *testing.T, phase Phase, objs ...client.Object) (string, error) {
	t.Helper()
	cli := kubescapeCluster(append([]client.Object{migrations(OwnName("kubescape"), "kubescape", Format, addonEntries(t, "kubescape"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{
		"namespace": "kubescape", "installWith": "vela",
		"releaseNamespace": "kubescape", "release": "kubescape", "apiService": kubescapeAPIService,
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "kubescape", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func kubescapeDeployment(name, namespace string, labels, annotations map[string]string) *appsv1.Deployment {
	l := map[string]string{"app.kubernetes.io/name": "kubescape-operator", "app": name}
	for k, v := range labels {
		l[k] = v
	}
	return &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: l, Annotations: annotations}}
}

func apiService(labels, annotations map[string]string, available string) *unstructured.Unstructured {
	a := &unstructured.Unstructured{Object: map[string]interface{}{
		"apiVersion": "apiregistration.k8s.io/v1",
		"kind":       "APIService",
		"metadata":   map[string]interface{}{"name": kubescapeAPIService},
	}}
	if available != "" {
		a.Object["status"] = map[string]interface{}{"conditions": []interface{}{
			map[string]interface{}{"type": "Available", "status": available, "message": "failing or missing response from https://10.43.0.9:443"},
		}}
	}
	a.SetLabels(labels)
	a.SetAnnotations(annotations)
	return a
}

func kubescapeRelease(namespace, name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": namespace}
}

// TestKubescapeExistingInstall runs the existing-install guard, ahead of every install.
func TestKubescapeExistingInstall(t *testing.T) {
	ours := map[string]string{"app.oam.dev/name": "addon-kubescape"}

	t.Run("a cluster with no Kubescape installs", func(t *testing.T) {
		out, err := runKubescape(t, PhaseGuard)
		require.NoError(t, err)
		require.Equal(t, "kubescape guard: existing-install\n", out)
	})

	t.Run("the addon's own Kubescape is no obstacle", func(t *testing.T) {
		rel := kubescapeRelease("kubescape", "kubescape")
		_, err := runKubescape(t, PhaseGuard, kubescapeDeployment("operator", "kubescape", ours, rel), kubescapeDeployment("storage", "kubescape", ours, rel), apiService(ours, rel, "True"))
		require.NoError(t, err)
	})

	t.Run("the addon's own Kubescape installed with Argo CD is no obstacle", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "kubescape:apps/Deployment:kubescape/operator"}
		_, err := runKubescape(t, PhaseGuard, kubescapeDeployment("operator", "kubescape", nil, argo))
		require.NoError(t, err)
	})

	t.Run("a plain helm install of the kubescape release in kubescape is taken over", func(t *testing.T) {
		rel := kubescapeRelease("kubescape", "kubescape")
		_, err := runKubescape(t, PhaseGuard, kubescapeDeployment("operator", "kubescape", nil, rel), apiService(nil, rel, "True"))
		require.NoError(t, err)
	})

	t.Run("refuses Kubescape from another release, naming each object and the ways out", func(t *testing.T) {
		rel := kubescapeRelease("security", "ks")
		_, err := runKubescape(t, PhaseGuard, kubescapeDeployment("operator", "security", nil, rel), apiService(nil, rel, "True"))
		require.EqualError(t, err, "existing-install refused: this cluster already runs Kubescape that the kubescape addon didn't install: "+
			"deployment security/operator (Helm release security/ks), apiservice "+kubescapeAPIService+" (Helm release security/ks). "+
			"Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses the kubescape release in another namespace", func(t *testing.T) {
		_, err := runKubescape(t, PhaseGuard, kubescapeDeployment("storage", "security", nil, kubescapeRelease("security", "kubescape")))
		require.ErrorContains(t, err, "deployment security/storage (Helm release security/kubescape)")
	})

	t.Run("refuses another server for the storage API alone", func(t *testing.T) {
		_, err := runKubescape(t, PhaseGuard, apiService(nil, nil, "True"))
		require.ErrorContains(t, err, "apiservice "+kubescapeAPIService+". Nothing was changed")
	})

	t.Run("an Argo CD Application of another name is not the addon's", func(t *testing.T) {
		argo := map[string]string{"argocd.argoproj.io/tracking-id": "security:apps/Deployment:kubescape/operator"}
		_, err := runKubescape(t, PhaseGuard, kubescapeDeployment("operator", "kubescape", nil, argo))
		require.ErrorContains(t, err, "deployment kubescape/operator")
	})

	t.Run("looks only at the chart's operator and storage", func(t *testing.T) {
		_, err := runKubescape(t, PhaseGuard, kubescapeDeployment("kubevuln", "security", nil, nil))
		require.NoError(t, err)
	})
}

func storageDeployment(replicas, ready int32) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: "storage", Namespace: "kubescape"},
		Spec:       appsv1.DeploymentSpec{Replicas: &replicas},
		Status:     appsv1.DeploymentStatus{ReadyReplicas: ready},
	}
}

// TestKubescapeStorageAvailable runs the storage-available verify, after every deploy.
func TestKubescapeStorageAvailable(t *testing.T) {
	t.Run("passes once the storage is ready and its APIService available", func(t *testing.T) {
		out, err := runKubescape(t, PhaseVerify, storageDeployment(1, 1), apiService(nil, nil, "True"))
		require.NoError(t, err)
		require.Equal(t, "kubescape verify: storage-available\n", out)
	})

	t.Run("waits for an APIService that isn't there", func(t *testing.T) {
		_, err := runKubescape(t, PhaseVerify, storageDeployment(1, 1))
		require.ErrorContains(t, err, "Kubescape's storage isn't serving yet, no APIService "+kubescapeAPIService+" yet:")
	})

	t.Run("waits for the storage, saying what the cluster sees meanwhile", func(t *testing.T) {
		_, err := runKubescape(t, PhaseVerify, storageDeployment(1, 0), apiService(nil, nil, "False"))
		require.ErrorContains(t, err, "the storage is 0 of 1 ready (kubectl -n kubescape describe pod -l app=storage), and meanwhile the cluster's API discovery fails for its group: waiting for it")
	})

	t.Run("waits for the APIService, naming why it isn't available", func(t *testing.T) {
		_, err := runKubescape(t, PhaseVerify, storageDeployment(1, 1), apiService(nil, nil, "False"))
		require.ErrorContains(t, err, "the APIService "+kubescapeAPIService+" isn't available: failing or missing response from https://10.43.0.9:443")
	})
}
