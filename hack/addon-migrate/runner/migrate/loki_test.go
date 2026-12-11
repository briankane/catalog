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
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

var vectorConfigGVK = schema.GroupVersionKind{Group: "vector.oam.dev", Version: "v1alpha1", Kind: "Config"}

// lokiCluster is a cluster with vector-controller's CRD served when withCRD, else a cluster where it was never installed.
func lokiCluster(withCRD bool, objs ...client.Object) client.Client {
	s := runtime.NewScheme()
	_ = clientgoscheme.AddToScheme(s)
	if withCRD {
		s.AddKnownTypeWithName(vectorConfigGVK, &unstructured.Unstructured{})
		s.AddKnownTypeWithName(vectorConfigGVK.GroupVersion().WithKind("ConfigList"), &unstructured.UnstructuredList{})
	}
	return fake.NewClientBuilder().WithScheme(s).WithObjects(objs...).Build()
}

func lokiOwned(app, component string) map[string]string {
	return map[string]string{"app.oam.dev/name": app, "app.oam.dev/component": component}
}

// loki032 is what 0.3.2 ran in ns.
func loki032(ns string) []client.Object {
	m := metav1.ObjectMeta{Name: "loki", Namespace: ns, Labels: lokiOwned("addon-loki", "loki")}
	c := metav1.ObjectMeta{Name: "loki", Namespace: ns, Labels: lokiOwned("addon-loki", "loki-config")}
	return []client.Object{
		&appsv1.Deployment{ObjectMeta: m},
		&corev1.Service{ObjectMeta: m},
		&corev1.ConfigMap{ObjectMeta: c},
	}
}

func vectorConfig(ns, name, app string) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetGroupVersionKind(vectorConfigGVK)
	u.SetNamespace(ns)
	u.SetName(name)
	if app != "" {
		u.SetLabels(map[string]string{"app.oam.dev/name": app})
	}
	return u
}

func runLoki(t *testing.T, cli client.Client, ns string, params Params) (string, error) {
	t.Helper()
	all := []client.Object{
		migrations(OwnName("loki"), "loki", Format, addonEntries(t, "loki")),
		&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: RecordName("loki"), Namespace: "vela-system"}},
	}
	for _, o := range all {
		require.NoError(t, cli.Create(context.Background(), o))
	}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "loki", Phase: PhasePre, Target: "22.0.1", Params: params,
		Context: map[string]interface{}{
			"namespace":   ns,
			"installWith": "vela",
			"record":      map[string]interface{}{"name": RecordName("loki"), "namespace": "vela-system"},
		},
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func gone(t *testing.T, cli client.Client, obj client.Object, ns string) bool {
	t.Helper()
	err := cli.Get(context.Background(), client.ObjectKey{Namespace: ns, Name: "loki"}, obj)
	return apierrors.IsNotFound(err)
}

// TestLokiUpgradeFrom032 runs the loki addon's migrations as its pre Job runs them.
func TestLokiUpgradeFrom032(t *testing.T) {
	t.Run("detects 0.3.2 and clears its Loki for the chart", func(t *testing.T) {
		r := require.New(t)
		cli := lokiCluster(true, loki032("o11y-system")...)
		out, err := runLoki(t, cli, "o11y-system", Params{Enabled: true})
		r.NoError(err)
		r.Contains(out, "0.3.2 to 22.0.1")
		r.True(gone(t, cli, &appsv1.Deployment{}, "o11y-system"), "Deployment")
		r.True(gone(t, cli, &corev1.Service{}, "o11y-system"), "Service")
		r.True(gone(t, cli, &corev1.ConfigMap{}, "o11y-system"), "ConfigMap")
	})

	t.Run("a cluster without vector-controller's CRD goes ahead", func(t *testing.T) {
		r := require.New(t)
		cli := lokiCluster(false, loki032("o11y-system")...)
		_, err := runLoki(t, cli, "o11y-system", Params{Enabled: true})
		r.NoError(err)
		r.True(gone(t, cli, &appsv1.Deployment{}, "o11y-system"))
	})

	t.Run("refuses while vector-controller Configs remain, naming each with its Application", func(t *testing.T) {
		r := require.New(t)
		objs := append(loki032("o11y-system"), vectorConfig("shop", "orders", "orders"), vectorConfig("ops", "by-hand", ""))
		cli := lokiCluster(true, objs...)
		_, err := runLoki(t, cli, "o11y-system", Params{Enabled: true})
		r.Error(err)
		r.Contains(err.Error(), "shop/orders (Application orders)")
		r.Contains(err.Error(), "ops/by-hand")
		r.Contains(err.Error(), "vector/v1alpha1/logs")
		r.False(gone(t, cli, &appsv1.Deployment{}, "o11y-system"), "nothing is cleared before the refusal")
	})

	t.Run("refuses a Loki of someone else's under the chart's names", func(t *testing.T) {
		r := require.New(t)
		objs := loki032("o11y-system")
		objs[1] = &corev1.Service{ObjectMeta: metav1.ObjectMeta{Name: "loki", Namespace: "o11y-system", Labels: lokiOwned("logging", "loki")}}
		cli := lokiCluster(false, objs...)
		_, err := runLoki(t, cli, "o11y-system", Params{Enabled: true})
		r.Error(err)
		r.Contains(err.Error(), "Service loki is not the 0.3.2 addon's")
		r.False(gone(t, cli, &corev1.Service{}, "o11y-system"))
	})

	t.Run("detects nothing on a fresh namespace and runs nothing", func(t *testing.T) {
		r := require.New(t)
		cli := lokiCluster(true)
		out, err := runLoki(t, cli, "o11y-system", Params{Enabled: true})
		r.NoError(err)
		r.Contains(out, "none to 22.0.1")
	})
}
