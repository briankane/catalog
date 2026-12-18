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
)

// runClusterAPI runs the cluster-api addon's guard as its Job runs it, against a cluster holding objs.
func runClusterAPI(t *testing.T, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName("cluster-api"), "cluster-api", Format, addonEntries(t, "cluster-api"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "cluster-api", Phase: PhaseGuard,
		Context: map[string]interface{}{"namespace": "capi-operator-system", "installWith": "vela"},
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func capiController(labels map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: "capi-controller-manager", Namespace: "capi-system", Labels: labels}}
}

func coreProvider(namespace, name string, labels map[string]string) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("operator.cluster.x-k8s.io/v1alpha2")
	u.SetKind("CoreProvider")
	u.SetNamespace(namespace)
	u.SetName(name)
	u.SetLabels(labels)
	return u
}

var capiOurs = map[string]string{"app.oam.dev/name": "addon-cluster-api"}

// TestClusterAPIExistingInstall runs the existing-install guard, ahead of every install.
func TestClusterAPIExistingInstall(t *testing.T) {
	t.Run("a cluster with no Cluster API installs", func(t *testing.T) {
		out, err := runClusterAPI(t)
		require.NoError(t, err)
		require.Equal(t, "cluster-api guard: existing-install\n", out)
	})

	t.Run("the addon's own core provider and controller are no obstacle", func(t *testing.T) {
		_, err := runClusterAPI(t, coreProvider("capi-system", "cluster-api", capiOurs), capiController(nil))
		require.NoError(t, err)
	})

	t.Run("the addon's core provider kept by an earlier disable is no obstacle", func(t *testing.T) {
		_, err := runClusterAPI(t, coreProvider("capi-system", "cluster-api", map[string]string{"addons.oam.dev/name": "cluster-api"}), capiController(nil))
		require.NoError(t, err)
	})

	t.Run("refuses a core provider another addon kept", func(t *testing.T) {
		_, err := runClusterAPI(t, coreProvider("capi-system", "cluster-api", map[string]string{"addons.oam.dev/name": "other"}), capiController(nil))
		require.ErrorContains(t, err, "didn't install: CoreProvider capi-system/cluster-api, Deployment capi-system/capi-controller-manager.")
	})

	t.Run("refuses Cluster API that clusterctl installed, naming it and the ways out", func(t *testing.T) {
		_, err := runClusterAPI(t, capiController(map[string]string{"cluster.x-k8s.io/provider": "cluster-api"}))
		require.EqualError(t, err, "existing-install refused: this cluster already runs Cluster API that the cluster-api addon didn't install: "+
			"Deployment capi-system/capi-controller-manager. Nothing was changed. "+
			"Enable the addon with chartInstall=false to use it, or remove it first")
	})

	t.Run("refuses another operator's core provider, wherever it is", func(t *testing.T) {
		_, err := runClusterAPI(t, coreProvider("other-capi", "cluster-api", nil), capiController(nil))
		require.ErrorContains(t, err, "didn't install: CoreProvider other-capi/cluster-api, Deployment capi-system/capi-controller-manager.")
	})

	t.Run("refuses a core provider of another's beside the addon's own", func(t *testing.T) {
		_, err := runClusterAPI(t, coreProvider("capi-system", "cluster-api", capiOurs), coreProvider("team-capi", "cluster-api", map[string]string{"app.oam.dev/name": "someone-else"}))
		require.ErrorContains(t, err, "didn't install: CoreProvider team-capi/cluster-api.")
	})
}

// runProvidersReady runs the providers-ready verify against a cluster holding objs, expecting the providers given.
func runProvidersReady(t *testing.T, providers []interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName("cluster-api"), "cluster-api", Format, addonEntries(t, "cluster-api"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "cluster-api", Phase: PhaseVerify,
		Context: map[string]interface{}{"namespace": "capi-operator-system", "installWith": "vela", "providers": providers},
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// provider is an operator provider of kind, with the conditions given as type=status:message.
func provider(kind, namespace, name string, conds ...[3]string) *unstructured.Unstructured {
	u := coreProvider(namespace, name, capiOurs)
	u.SetKind(kind)
	if len(conds) > 0 {
		var cs []interface{}
		for _, c := range conds {
			cs = append(cs, map[string]interface{}{"type": c[0], "status": c[1], "message": c[2]})
		}
		u.Object["status"] = map[string]interface{}{"conditions": cs}
	}
	return u
}

func want(kind, namespace, name string) map[string]interface{} {
	return map[string]interface{}{"kind": kind, "namespace": namespace, "name": name}
}

// TestClusterAPIProvidersReady runs the providers-ready verify, after every deploy.
func TestClusterAPIProvidersReady(t *testing.T) {
	core := want("CoreProvider", "capi-system", "cluster-api")
	k3s := want("BootstrapProvider", "capi-k3s-bootstrap-system", "k3s")

	t.Run("passes once every provider is Ready", func(t *testing.T) {
		_, err := runProvidersReady(t, []interface{}{core, k3s},
			provider("CoreProvider", "capi-system", "cluster-api", [3]string{"Ready", "True", "Deployment has minimum availability."}),
			provider("BootstrapProvider", "capi-k3s-bootstrap-system", "k3s", [3]string{"Ready", "True", "ok"}))
		require.NoError(t, err)
	})

	t.Run("waits for a provider the operator can't install, with the operator's reason", func(t *testing.T) {
		_, err := runProvidersReady(t, []interface{}{core, k3s},
			provider("CoreProvider", "capi-system", "cluster-api", [3]string{"Ready", "True", "ok"}),
			provider("BootstrapProvider", "capi-k3s-bootstrap-system", "k3s", [3]string{"PreflightCheckPassed", "False", "Either Selector, OCI URL or provider URL must be provided for a not predefined provider"}))
		require.ErrorContains(t, err, "1 of 2 providers aren't ready yet, first BootstrapProvider capi-k3s-bootstrap-system/k3s "+
			"(PreflightCheckPassed: Either Selector, OCI URL or provider URL must be provided for a not predefined provider): waiting for them")
	})

	t.Run("waits for a provider with no status yet", func(t *testing.T) {
		_, err := runProvidersReady(t, []interface{}{core}, provider("CoreProvider", "capi-system", "cluster-api"))
		require.ErrorContains(t, err, "CoreProvider capi-system/cluster-api (not reported yet)")
	})

	t.Run("waits for a provider that isn't there", func(t *testing.T) {
		_, err := runProvidersReady(t, []interface{}{core})
		require.ErrorContains(t, err, "1 of 1 providers aren't ready yet, first CoreProvider capi-system/cluster-api (")
	})
}
