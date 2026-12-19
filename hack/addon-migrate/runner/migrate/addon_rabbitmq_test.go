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
	coordinationv1 "k8s.io/api/coordination/v1"
	corev1 "k8s.io/api/core/v1"
	rbacv1 "k8s.io/api/rbac/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

const rmqAddon = "rabbitmq-operator"

var rmqCRDs = []interface{}{"rabbitmqclusters.rabbitmq.com", "vhosts.rabbitmq.com"}

// rmqClusterScoped reads cluster-scoped kinds as the API server does, ignoring the namespace kube.#Read always sends.
type rmqClusterScoped struct{ client.Client }

func (c rmqClusterScoped) Get(ctx context.Context, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
	switch obj.GetObjectKind().GroupVersionKind().Kind {
	case "Namespace", "ClusterRole", "ClusterRoleBinding", "CustomResourceDefinition", "ValidatingWebhookConfiguration", "MutatingWebhookConfiguration", "ResourceTracker":
		key.Namespace = ""
	}
	return c.Client.Get(ctx, key, obj, opts...)
}

// runRMQ runs one of the addon's phases as its Job runs it, against a cluster holding objs, with Flux serving
// HelmRelease at v2. A pre phase targets 2.23.3, with the record the template makes.
func runRMQ(t *testing.T, phase Phase, params Params, ctx map[string]interface{}, objs ...client.Object) (client.Client, string, error) {
	t.Helper()
	all := append([]client.Object{migrations(OwnName(rmqAddon), rmqAddon, Format, addonEntries(t, rmqAddon))}, objs...)
	c := map[string]interface{}{"namespace": "rabbitmq-system", "installWith": "vela"}
	switch phase {
	case PhaseGuard:
		c["namespaces"], c["watched"], c["everywhere"] = []interface{}{}, []interface{}{"rabbitmq"}, false
	case PhaseVerify:
		c["crds"] = rmqCRDs
	default:
		all = append(all, &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: RecordName(rmqAddon), Namespace: "vela-system"}})
		c["record"] = map[string]interface{}{"name": RecordName(rmqAddon), "namespace": "vela-system"}
	}
	for k, v := range ctx {
		c[k] = v
	}
	cli := rmqClusterScoped{fluxServing("v2", all...)}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: rmqAddon, Phase: phase, Target: "2.23.3", Params: params, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return cli, out.String(), err
}

var rmqOwn = map[string]string{"app.oam.dev/name": "addon-rabbitmq-operator"}

func rmqDeployment(namespace, name, image string, labels, annotations map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels, Annotations: annotations},
		Spec: appsv1.DeploymentSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "operator", Image: image}},
		}}},
	}
}

// rmq1x is 1.x's HelmRelease in the namespace its namespace parameter named, and the two operators its Helm release
// made there, as Bitnami's chart names and labels them.
func rmq1x(namespace string) []client.Object {
	hr := helmRelease("v2", namespace, "rabbitmq-operator", "", "3.2.2")
	hr.SetLabels(rmqOwn)
	_ = unstructured.SetNestedField(hr.Object, "rabbitmq-cluster-operator", "spec", "chart", "spec", "chart")
	helm := map[string]string{"meta.helm.sh/release-name": "rabbitmq-operator", "meta.helm.sh/release-namespace": namespace}
	return []client.Object{
		hr,
		rmqDeployment(namespace, "rabbitmq-operator-rabbitmq-cluster-operator", "docker.io/bitnamilegacy/rabbitmq-cluster-operator:2.1.0-scratch-r1",
			map[string]string{"app.kubernetes.io/name": "rabbitmq-cluster-operator"}, helm),
		rmqDeployment(namespace, "rabbitmq-operator-rabbitmq-messaging-topology-operator", "docker.io/bitnamilegacy/rmq-messaging-topology-operator:1.10.0-scratch-r0",
			map[string]string{"app.kubernetes.io/name": "rmq-messaging-topology-operator"}, helm),
	}
}

// rmqCluster is a RabbitmqCluster and the StatefulSet its operator made, running image.
func rmqCluster(namespace, name, image string, labels map[string]interface{}) []client.Object {
	rc := &unstructured.Unstructured{Object: map[string]interface{}{"spec": map[string]interface{}{"replicas": int64(1)}}}
	rc.SetGroupVersionKind(schema.GroupVersionKind{Group: "rabbitmq.com", Version: "v1beta1", Kind: "RabbitmqCluster"})
	rc.SetNamespace(namespace)
	rc.SetName(name)
	if labels != nil {
		l := map[string]string{}
		for k, v := range labels {
			l[k] = v.(string)
		}
		rc.SetLabels(l)
	}
	sts := &appsv1.StatefulSet{
		ObjectMeta: metav1.ObjectMeta{Name: name + "-server", Namespace: namespace},
		Spec: appsv1.StatefulSetSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			InitContainers: []corev1.Container{{Name: "setup-container", Image: image}},
			Containers:     []corev1.Container{{Name: "rabbitmq", Image: image}},
		}}},
	}
	return []client.Object{rc, sts}
}

func rmqImages(t *testing.T, cli client.Client, namespace, name string) (string, string) {
	t.Helper()
	sts := &appsv1.StatefulSet{}
	require.NoError(t, cli.Get(context.Background(), client.ObjectKey{Namespace: namespace, Name: name + "-server"}, sts))
	return sts.Spec.Template.Spec.Containers[0].Image, sts.Spec.Template.Spec.InitContainers[0].Image
}

func rmqPaused(t *testing.T, cli client.Client, namespace, name string) bool {
	t.Helper()
	rc := &unstructured.Unstructured{}
	rc.SetGroupVersionKind(schema.GroupVersionKind{Group: "rabbitmq.com", Version: "v1beta1", Kind: "RabbitmqCluster"})
	require.NoError(t, cli.Get(context.Background(), client.ObjectKey{Namespace: namespace, Name: name}, rc))
	return rc.GetLabels()["rabbitmq.com/pauseReconciliation"] == "true"
}

var rmqPause = map[string]interface{}{"rabbitmq.com/pauseReconciliation": "true"}

// TestRabbitmqExistingInstall runs the existing-install guard, ahead of every install.
func TestRabbitmqExistingInstall(t *testing.T) {
	t.Run("a cluster with no RabbitMQ operator installs", func(t *testing.T) {
		_, out, err := runRMQ(t, PhaseGuard, Params{}, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})

	t.Run("the addon's own operators and objects are no obstacle", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil,
			rmqDeployment("rabbitmq-system", "rabbitmq-cluster-operator", "ghcr.io/rabbitmq/cluster-operator:2.23.3", rmqOwn, nil),
			rmqDeployment("rabbitmq-system", "messaging-topology-operator", "ghcr.io/rabbitmq/messaging-topology-operator:1.20.6", rmqOwn, nil),
			&rbacv1.ClusterRole{ObjectMeta: metav1.ObjectMeta{Name: "rabbitmq-cluster-operator-role", Labels: rmqOwn}})
		require.NoError(t, err)
	})

	t.Run("1.x's operators are no obstacle while its HelmRelease holds them: the upgrade retires them", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, rmq1x("rabbitmq-operator")...)
		require.NoError(t, err)
	})

	t.Run("refuses 1.x's operators once nothing holds them", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, rmq1x("rabbitmq-operator")[1:]...)
		require.EqualError(t, err, "existing-install refused: this cluster already runs a RabbitMQ operator that the rabbitmq-operator addon didn't install: "+
			"Deployment rabbitmq-operator/rabbitmq-operator-rabbitmq-cluster-operator, Deployment rabbitmq-operator/rabbitmq-operator-rabbitmq-messaging-topology-operator. Nothing was changed. "+
			"Enable the addon with installOperator=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses RabbitMQ's own cluster-operator.yml, by its image", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, rmqDeployment("rabbitmq-system", "rabbitmq-cluster-operator", "rabbitmqoperator/cluster-operator:2.20.0", nil, nil),
			rmqDeployment("brokers", "topology", "registry.example.com/rabbitmq/messaging-topology-operator@sha256:abc", nil, nil))
		require.ErrorContains(t, err, "Deployment brokers/topology.")
		_, _, err = runRMQ(t, PhaseGuard, Params{}, nil, rmqDeployment("rabbitmq-system", "rabbitmq-cluster-operator", "ghcr.io/rabbitmq/cluster-operator:2.20.0", nil, nil))
		require.ErrorContains(t, err, "Deployment rabbitmq-system/rabbitmq-cluster-operator.")
	})

	t.Run("looks only at RabbitMQ's operators", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, rmqDeployment("shop", "rabbitmq", "rabbitmq:4.4.2-management", nil, nil))
		require.NoError(t, err)
	})

	t.Run("refuses what another install left behind under the addon's names", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, &rbacv1.ClusterRole{ObjectMeta: metav1.ObjectMeta{Name: "messaging-topology-manager-role"}})
		require.EqualError(t, err, "existing-install refused: this cluster holds the RabbitMQ operators' ClusterRole messaging-topology-manager-role, which the rabbitmq-operator addon didn't make: "+
			"another install left them, or still uses them. Nothing was changed. Delete them first, or enable the addon with installOperator=false")
	})
}

// TestRabbitmqNamespacesCovered runs the namespaces-covered guard, ahead of every install.
func TestRabbitmqNamespacesCovered(t *testing.T) {
	t.Run("a cluster in a watched namespace is covered", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, rmqCluster("rabbitmq", "events", "rabbitmq:4.4.2-management", nil)...)
		require.NoError(t, err)
	})

	t.Run("refuses a cluster the operators wouldn't manage, as 1.x watched every namespace", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, rmqCluster("shop", "events", "rabbitmq:4.2.4-management", nil)...)
		require.EqualError(t, err, "namespaces-covered refused: RabbitmqCluster shop/events sits in a namespace namespaces doesn't list, so the operators wouldn't manage it. Nothing was changed. Add its namespace to namespaces, or move it first")
	})

	t.Run("a paused cluster, or one the operator can't run, is left alone", func(t *testing.T) {
		objs := append(rmqCluster("shop", "paused", "rabbitmq:4.4.2-management", rmqPause), rmqCluster("shop", "old", "docker.io/bitnami/rabbitmq:3.10.14-debian-11-r1", nil)...)
		_, _, err := runRMQ(t, PhaseGuard, Params{}, nil, objs...)
		require.NoError(t, err)
	})

	t.Run("namespaces [\"*\"] covers every namespace", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseGuard, Params{}, map[string]interface{}{"everywhere": true, "watched": []interface{}{}}, rmqCluster("shop", "events", "rabbitmq:4.4.2-management", nil)...)
		require.NoError(t, err)
	})
}

// rmqTracker is a hub ResourceTracker of 1.x's Application, recording its HelmRelease on cluster.
func rmqTracker(name, cluster string) *unstructured.Unstructured {
	rt := &unstructured.Unstructured{Object: map[string]interface{}{"spec": map[string]interface{}{"managedResources": []interface{}{
		map[string]interface{}{"apiVersion": "v1", "kind": "Namespace", "name": "rabbitmq-operator", "component": "ns-rabbitmq-operator", "cluster": cluster},
		map[string]interface{}{"apiVersion": "helm.toolkit.fluxcd.io/v2beta1", "kind": "HelmRelease", "name": "rabbitmq-operator", "namespace": "rabbitmq-operator", "component": "rabbitmq-operator", "cluster": cluster},
	}}}}
	rt.SetGroupVersionKind(schema.GroupVersionKind{Group: "core.oam.dev", Version: "v1beta1", Kind: "ResourceTracker"})
	rt.SetName(name)
	rt.SetLabels(map[string]string{"app.oam.dev/name": "addon-rabbitmq-operator", "app.oam.dev/namespace": "vela-system"})
	return rt
}

// rmqApp is the addon's Application as the upgrade wrote it, placing the operators on clusters.
func rmqApp(clusters ...string) *unstructured.Unstructured {
	cs := []interface{}{}
	for _, c := range clusters {
		cs = append(cs, c)
	}
	app := &unstructured.Unstructured{Object: map[string]interface{}{"spec": map[string]interface{}{"policies": []interface{}{
		map[string]interface{}{"type": "topology", "name": "deploy-rabbitmq-operator", "properties": map[string]interface{}{"clusters": cs}},
	}}}}
	app.SetGroupVersionKind(schema.GroupVersionKind{Group: "core.oam.dev", Version: "v1beta1", Kind: "Application"})
	app.SetNamespace("vela-system")
	app.SetName("addon-rabbitmq-operator")
	return app
}

// TestRabbitmqFrom1x runs the pre phase of an upgrade from 1.x.
func TestRabbitmqFrom1x(t *testing.T) {
	on := Params{Enabled: true}

	t.Run("detects 1.x by its HelmRelease; with migrations off, changes nothing", func(t *testing.T) {
		cli, out, err := runRMQ(t, PhasePre, Params{}, nil, rmq1x("rabbitmq-operator")[:1]...)
		require.NoError(t, err)
		require.Contains(t, out, "1.0.0")
		hr := helmRelease("v2", "rabbitmq-operator", "rabbitmq-operator", "", "")
		require.NoError(t, cli.Get(context.Background(), client.ObjectKeyFromObject(hr), hr), "1.x's HelmRelease stays")
	})

	t.Run("detects 1.x by the operators its release left, once the HelmRelease is gone", func(t *testing.T) {
		_, out, _ := runRMQ(t, PhasePre, on, nil, rmq1x("rabbitmq-operator")[1:]...)
		require.Contains(t, out, "1.0.0")
	})

	t.Run("clusters-covered refuses dropping a cluster 1.x installed the operator on", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqTracker("addon-rabbitmq-operator-v1", ""), rmqTracker("addon-rabbitmq-operator-v1-spoke-1", "spoke-1"), rmqApp("local"))
		_, _, err := runRMQ(t, PhasePre, on, nil, objs...)
		require.ErrorContains(t, err, "clusters-covered refused: 1.x installed the operator on cluster spoke-1, which clusters doesn't list. "+
			"Upgrading would remove it there and leave its RabbitMQ clusters with no operator. List it in clusters, or set clusters to what you want and move those brokers first. Nothing was changed")
	})

	t.Run("clusters-covered passes where clusters lists every one", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqTracker("addon-rabbitmq-operator-v1", ""), rmqTracker("addon-rabbitmq-operator-v1-spoke-1", "spoke-1"), rmqApp("local", "spoke-1"))
		cli, _, err := runRMQ(t, PhasePre, on, nil, objs...)
		require.NoError(t, err)
		hr := helmRelease("v2", "rabbitmq-operator", "rabbitmq-operator", "", "")
		require.True(t, apierrors.IsNotFound(cli.Get(context.Background(), client.ObjectKeyFromObject(hr), hr)), "retire-1x deletes 1.x's HelmRelease")
	})

	t.Run("legacy-clusters refuses a 3.10 cluster when pause-legacy is off, changing nothing", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqCluster("rabbitmq-operator", "events", "docker.io/bitnami/rabbitmq:3.10.14-debian-11-r1", nil)...)
		cli, _, err := runRMQ(t, PhasePre, Params{Enabled: true, Entries: map[string]bool{"pause-legacy": false}}, nil, objs...)
		require.ErrorContains(t, err, "legacy-clusters refused: RabbitmqCluster rabbitmq-operator/events runs RabbitMQ 3.10.14, which operator 2.23 can't run (its startup probe needs RabbitMQ 4.2.4). Nothing was changed.")
		require.False(t, rmqPaused(t, cli, "rabbitmq-operator", "events"))
		hr := helmRelease("v2", "rabbitmq-operator", "rabbitmq-operator", "", "")
		require.NoError(t, cli.Get(context.Background(), client.ObjectKeyFromObject(hr), hr), "1.x's HelmRelease stays")
	})

	t.Run("pauses a 3.10 cluster, moves its images to bitnamilegacy, then retires 1.x", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqCluster("rabbitmq-operator", "events", "docker.io/bitnami/rabbitmq:3.10.14-debian-11-r1", nil)...)
		objs = append(objs, rmqCluster("shop", "short", "bitnami/rabbitmq:3.13.7", nil)...)
		cli, _, err := runRMQ(t, PhasePre, on, nil, objs...)
		require.NoError(t, err)
		require.True(t, rmqPaused(t, cli, "rabbitmq-operator", "events"))
		main, init := rmqImages(t, cli, "rabbitmq-operator", "events")
		require.Equal(t, "docker.io/bitnamilegacy/rabbitmq:3.10.14-debian-11-r1", main)
		require.Equal(t, "docker.io/bitnamilegacy/rabbitmq:3.10.14-debian-11-r1", init)
		main, _ = rmqImages(t, cli, "shop", "short")
		require.Equal(t, "docker.io/bitnamilegacy/rabbitmq:3.13.7", main, "Docker Hub's short spelling moves too")
	})

	t.Run("a cluster on 4.2.4 or later is left for the new operator to adopt", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqCluster("rabbitmq", "modern", "rabbitmq:4.2.4-management", nil)...)
		cli, _, err := runRMQ(t, PhasePre, on, nil, objs...)
		require.NoError(t, err)
		require.False(t, rmqPaused(t, cli, "rabbitmq", "modern"))
		main, _ := rmqImages(t, cli, "rabbitmq", "modern")
		require.Equal(t, "rabbitmq:4.2.4-management", main)
	})

	t.Run("legacy-clusters lets a 4.2.4 cluster through with pause-legacy off", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqCluster("rabbitmq", "modern", "rabbitmq:4.2.4-management", nil)...)
		_, _, err := runRMQ(t, PhasePre, Params{Enabled: true, Entries: map[string]bool{"pause-legacy": false}}, nil, objs...)
		require.NoError(t, err)
	})
	t.Run("a cluster whose version can't be read counts as one the operator can't run", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqCluster("rabbitmq", "digest", "registry.example.com/rabbitmq@sha256:abc", nil)...)
		_, _, err := runRMQ(t, PhasePre, Params{Enabled: true, Entries: map[string]bool{"pause-legacy": false}}, nil, objs...)
		require.ErrorContains(t, err, "RabbitmqCluster rabbitmq/digest runs RabbitMQ of unknown version (registry.example.com/rabbitmq@sha256:abc)")
	})

	t.Run("a cluster paused by hand passes with pause-legacy off, and keeps its images with legacy-images off", func(t *testing.T) {
		objs := append(rmq1x("rabbitmq-operator")[:1], rmqCluster("rabbitmq", "events", "docker.io/bitnami/rabbitmq:3.10.14-debian-11-r1", rmqPause)...)
		cli, _, err := runRMQ(t, PhasePre, Params{Enabled: true, Entries: map[string]bool{"pause-legacy": false, "legacy-images": false}}, nil, objs...)
		require.NoError(t, err)
		main, _ := rmqImages(t, cli, "rabbitmq", "events")
		require.Equal(t, "docker.io/bitnami/rabbitmq:3.10.14-debian-11-r1", main)
	})

	t.Run("retire-1x waits while 1.x's operators still run", func(t *testing.T) {
		cli, _, err := runRMQ(t, PhasePre, on, nil, rmq1x("rabbitmq-operator")...)
		require.ErrorContains(t, err, "waiting for Flux to uninstall 1.x's release: Deployment rabbitmq-operator/rabbitmq-operator-rabbitmq-cluster-operator still runs")
		hr := helmRelease("v2", "rabbitmq-operator", "rabbitmq-operator", "", "")
		require.True(t, apierrors.IsNotFound(cli.Get(context.Background(), client.ObjectKeyFromObject(hr), hr)))
	})
}

func rmqReady(kind, name, namespace string, conds ...string) *unstructured.Unstructured {
	o := &unstructured.Unstructured{Object: map[string]interface{}{}}
	cs := []interface{}{}
	for i := 0; i+1 < len(conds); i += 2 {
		cs = append(cs, map[string]interface{}{"type": conds[i], "status": conds[i+1]})
	}
	_ = unstructured.SetNestedSlice(o.Object, cs, "status", "conditions")
	switch kind {
	case "Certificate":
		o.SetGroupVersionKind(schema.GroupVersionKind{Group: "cert-manager.io", Version: "v1", Kind: kind})
	case "CustomResourceDefinition":
		o.SetGroupVersionKind(schema.GroupVersionKind{Group: "apiextensions.k8s.io", Version: "v1", Kind: kind})
	default:
		o.SetGroupVersionKind(schema.GroupVersionKind{Group: "admissionregistration.k8s.io", Version: "v1", Kind: kind})
		_ = unstructured.SetNestedSlice(o.Object, []interface{}{map[string]interface{}{"name": "x", "clientConfig": map[string]interface{}{"caBundle": conds[0]}}}, "webhooks")
		o.Object["status"] = nil
		delete(o.Object, "status")
	}
	o.SetName(name)
	o.SetNamespace(namespace)
	return o
}

// rmqRunning is both operators as the addon runs them, ready, with what they need.
func rmqRunning(caBundle, certReady string) []client.Object {
	objs := []client.Object{}
	for _, n := range rmqCRDs {
		objs = append(objs, rmqReady("CustomResourceDefinition", n.(string), "", "Established", "True"))
	}
	one := int32(1)
	for _, o := range []struct{ deployment, lease, cert string }{
		{"rabbitmq-cluster-operator", "rabbitmq-cluster-operator-leader-election", "cluster-operator-serving-cert"},
		{"messaging-topology-operator", "messaging-topology-operator-leader-election", "messaging-topology-serving-cert"},
	} {
		d := rmqDeployment("rabbitmq-system", o.deployment, "ghcr.io/rabbitmq/x:1", rmqOwn, nil)
		d.Spec.Replicas = &one
		d.Status.ReadyReplicas = 1
		objs = append(objs, d,
			&coordinationv1.Lease{ObjectMeta: metav1.ObjectMeta{Name: o.lease, Namespace: "rabbitmq-system"}},
			rmqReady("Certificate", o.cert, "rabbitmq-system", "Ready", certReady))
	}
	for _, w := range []string{"cluster-operator", "messaging-topology"} {
		objs = append(objs, rmqReady("MutatingWebhookConfiguration", w+"-mutating-webhook-configuration", "", caBundle),
			rmqReady("ValidatingWebhookConfiguration", w+"-validating-webhook-configuration", "", caBundle))
	}
	return objs
}

// TestRabbitmqOperatorsReady runs the operators-ready check, after every install.
func TestRabbitmqOperatorsReady(t *testing.T) {
	t.Run("passes once everything is up", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseVerify, Params{}, nil, rmqRunning("Q0E=", "True")...)
		require.NoError(t, err)
	})

	t.Run("names the CRDs first when nothing is there", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseVerify, Params{}, nil)
		require.ErrorContains(t, err, "the RabbitMQ operators aren't running yet: CRD rabbitmqclusters.rabbitmq.com, vhosts.rabbitmq.com isn't established yet")
	})

	t.Run("names cert-manager when it hasn't issued a webhook certificate", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseVerify, Params{}, nil, rmqRunning("Q0E=", "False")...)
		require.ErrorContains(t, err, "cert-manager hasn't issued rabbitmq-cluster-operator's webhook certificate rabbitmq-system/cluster-operator-serving-cert yet")
	})

	t.Run("names the CA injector when a webhook has no CA", func(t *testing.T) {
		_, _, err := runRMQ(t, PhaseVerify, Params{}, nil, rmqRunning("", "True")...)
		require.ErrorContains(t, err, "cert-manager's CA injector hasn't put a CA into cluster-operator-mutating-webhook-configuration yet")
	})

	t.Run("names an operator that isn't ready", func(t *testing.T) {
		objs := rmqRunning("Q0E=", "True")
		for _, o := range objs {
			if d, ok := o.(*appsv1.Deployment); ok && d.Name == "messaging-topology-operator" {
				d.Status.ReadyReplicas = 0
			}
		}
		_, _, err := runRMQ(t, PhaseVerify, Params{}, nil, objs...)
		require.ErrorContains(t, err, "messaging-topology-operator 0 of 1 ready")
	})
}
