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
	"os"
	"path/filepath"
	"testing"
	"time"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
	"github.com/google/cel-go/cel"
	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/util/version"
	celconfig "k8s.io/apiserver/pkg/apis/cel"
	"k8s.io/apiserver/pkg/cel/environment"
	"k8s.io/apiserver/pkg/cel/library"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

var mysqlCRDs = []interface{}{"perconaservermysqls.ps.percona.com", "perconaservermysqlbackups.ps.percona.com"}

// runMySQL runs one of the mysql addon's checks as its Job runs it, against a cluster holding objs.
func runMySQL(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := mysqlClusterScoped{fakeClient(append([]client.Object{migrations(OwnName("mysql"), "mysql", Format, addonEntries(t, "mysql"))}, objs...)...)}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{
		"namespace": "mysql-system", "installWith": "vela", "namespaces": []interface{}{}, "release": "mysql",
		"crds": mysqlCRDs, "deployment": "mysql-operator",
	}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "mysql", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// mysqlClusterScoped reads cluster-scoped kinds as the API server does, ignoring the namespace kube.#Read always sends.
type mysqlClusterScoped struct{ client.Client }

func (c mysqlClusterScoped) Get(ctx context.Context, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
	switch obj.GetObjectKind().GroupVersionKind().Kind {
	case "Namespace", "CustomResourceDefinition":
		key.Namespace = ""
	}
	return c.Client.Get(ctx, key, obj, opts...)
}

var addonMySQL = map[string]string{"app.oam.dev/name": "addon-mysql"}

func mysqlOperator(namespace, name, image string, labels, annotations map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels, Annotations: annotations},
		Spec: appsv1.DeploymentSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "manager", Image: image}},
		}}},
	}
}

func mysqlHelmAnnotations(name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": "mysql-system"}
}

const mysqlImage = "percona/percona-server-mysql-operator:1.3.0"

// TestMySQLExistingInstall runs the existing-install guard, ahead of every install.
func TestMySQLExistingInstall(t *testing.T) {
	t.Run("a cluster with no Percona Operator installs", func(t *testing.T) {
		out, err := runMySQL(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})

	t.Run("the addon's own operator is no obstacle", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil, mysqlOperator("mysql-system", "mysql-operator", mysqlImage, addonMySQL, mysqlHelmAnnotations("mysql")))
		require.NoError(t, err)
	})

	t.Run("the addon's own operator with no Helm release, as Argo CD installs it, is no obstacle", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil, mysqlOperator("mysql-system", "mysql-operator", mysqlImage, addonMySQL, nil))
		require.NoError(t, err)
	})

	t.Run("lets be the release in its namespace that releaseName takes over", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, map[string]interface{}{"release": "ps-operator"},
			mysqlOperator("mysql-system", "mysql-operator", mysqlImage, nil, mysqlHelmAnnotations("ps-operator")))
		require.NoError(t, err)
	})

	t.Run("refuses a Helm release under another name, naming it and the ways out", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil, mysqlOperator("mysql-system", "mysql-operator", mysqlImage, nil, mysqlHelmAnnotations("ps-operator")))
		require.EqualError(t, err, "existing-install refused: this cluster already runs the Percona Operator for MySQL in a way the mysql addon can't take over: "+
			"Deployment mysql-system/mysql-operator (Helm release ps-operator). Nothing was changed. "+
			"Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses Percona's bundle.yaml in a namespace of its own", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil, mysqlOperator("percona", "mysql-operator", mysqlImage, nil, nil))
		require.ErrorContains(t, err, "Deployment percona/mysql-operator. Nothing was changed.")
	})

	t.Run("refuses the addon's release name in another namespace", func(t *testing.T) {
		d := mysqlOperator("db", "mysql-operator", mysqlImage, nil, map[string]string{"meta.helm.sh/release-name": "mysql"})
		_, err := runMySQL(t, PhaseGuard, nil, d)
		require.ErrorContains(t, err, "Deployment db/mysql-operator (Helm release mysql).")
	})

	t.Run("finds an operator under another name by its image", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil, mysqlOperator("db", "db-operator", "registry.example.com/percona/percona-server-mysql-operator@sha256:abc", nil, nil))
		require.ErrorContains(t, err, "Deployment db/db-operator.")
	})

	t.Run("finds Percona's bundle.yaml by its name, whatever its image", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil, mysqlOperator("db", "percona-server-mysql-operator", "registry.example.com/db/manager:v1", nil, nil))
		require.ErrorContains(t, err, "Deployment db/percona-server-mysql-operator.")
	})

	t.Run("looks only at this operator, not MySQL itself, Bitpoke's mysql-operator or Percona's for XtraDB Cluster", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil,
			mysqlOperator("db", "mysql", "percona/percona-server:8.4.11-11.1", nil, nil),
			mysqlOperator("mysql-operator", "mysql-operator", "docker.io/bitpoke/mysql-operator:v0.6.2", nil, nil),
			mysqlOperator("db", "percona-xtradb-cluster-operator", "percona/percona-xtradb-cluster-operator:1.20.0", nil, nil))
		require.NoError(t, err)
	})

	t.Run("names every operator it found", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil,
			mysqlOperator("a", "ps-operator", mysqlImage, nil, nil),
			mysqlOperator("b", "ps-operator", mysqlImage, nil, nil))
		require.ErrorContains(t, err, "Deployment a/ps-operator, Deployment b/ps-operator.")
	})
}

// TestMySQLNamespacesExist runs the namespaces-exist guard, ahead of every install.
func TestMySQLNamespacesExist(t *testing.T) {
	ns := func(n string) *corev1.Namespace { return &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: n}} }

	t.Run("passes when every listed namespace exists", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, map[string]interface{}{"namespaces": []interface{}{"payments", "orders"}}, ns("payments"), ns("orders"))
		require.NoError(t, err)
	})

	t.Run("refuses a namespace that doesn't exist, before anything changes", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, map[string]interface{}{"namespaces": []interface{}{"payments", "orders"}}, ns("orders"))
		require.EqualError(t, err, "namespaces-exist refused: namespaces lists payments, which doesn't exist on this cluster. Nothing was changed. Create it first, or take it out of namespaces")
	})

	t.Run("reads nothing with no namespace to check", func(t *testing.T) {
		_, err := runMySQL(t, PhaseGuard, nil)
		require.NoError(t, err)
	})
}

func mysqlCRD(name string, established bool) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("apiextensions.k8s.io/v1")
	u.SetKind("CustomResourceDefinition")
	u.SetName(name)
	if established {
		_ = unstructured.SetNestedSlice(u.Object, []interface{}{map[string]interface{}{"type": "Established", "status": "True"}}, "status", "conditions")
	}
	return u
}

func readyMySQLOperator(want *int32, ready int32) *appsv1.Deployment {
	d := mysqlOperator("mysql-system", "mysql-operator", mysqlImage, addonMySQL, nil)
	d.Spec.Replicas = want
	d.Status.ReadyReplicas = ready
	return d
}

func mysqlOperatorPod(reason string) *corev1.Pod {
	return &corev1.Pod{
		ObjectMeta: metav1.ObjectMeta{Name: "mysql-operator-abc", Namespace: "mysql-system", Labels: map[string]string{
			"app.kubernetes.io/name": "ps-operator",
		}},
		Status: corev1.PodStatus{ContainerStatuses: []corev1.ContainerStatus{{
			Name: "manager", State: corev1.ContainerState{Waiting: &corev1.ContainerStateWaiting{Reason: reason}},
		}}},
	}
}

// TestMySQLOperatorReady runs the operator-ready check, after every deploy.
func TestMySQLOperatorReady(t *testing.T) {
	one, two := int32(1), int32(2)
	crds := []client.Object{mysqlCRD("perconaservermysqls.ps.percona.com", true), mysqlCRD("perconaservermysqlbackups.ps.percona.com", true)}
	with := func(objs ...client.Object) []client.Object {
		return append(append([]client.Object{}, crds...), objs...)
	}

	t.Run("passes once the CRDs are established and the operator is ready", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, with(readyMySQLOperator(&one, 1))...)
		require.NoError(t, err)
	})

	t.Run("a Deployment with no replicas set wants one", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, with(readyMySQLOperator(nil, 1))...)
		require.NoError(t, err)
	})

	t.Run("waits for every replica asked for", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, with(readyMySQLOperator(&two, 1))...)
		require.ErrorContains(t, err, "the Percona Operator for MySQL isn't running yet: operator 1 of 2 ready: waiting for it")
	})

	t.Run("waits for a CRD, naming it", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, mysqlCRD("perconaservermysqls.ps.percona.com", true), mysqlCRD("perconaservermysqlbackups.ps.percona.com", false), readyMySQLOperator(&one, 1))
		require.ErrorContains(t, err, "the Percona Operator for MySQL isn't running yet: CRD perconaservermysqlbackups.ps.percona.com isn't established yet: waiting for it")
	})

	t.Run("waits for a CRD that isn't there yet", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, mysqlCRD("perconaservermysqls.ps.percona.com", true), readyMySQLOperator(&one, 1))
		require.ErrorContains(t, err, "CRD perconaservermysqlbackups.ps.percona.com isn't established yet")
	})

	t.Run("names what keeps the operator's pod waiting", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, with(readyMySQLOperator(&one, 0), mysqlOperatorPod("ImagePullBackOff"))...)
		require.ErrorContains(t, err, "the Percona Operator for MySQL isn't running yet: operator 0 of 1 ready, pod mysql-operator-abc ImagePullBackOff: waiting for it")
	})

	t.Run("waits for the operator with no pod yet", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, with(readyMySQLOperator(&one, 0))...)
		require.ErrorContains(t, err, "the Percona Operator for MySQL isn't running yet: operator 0 of 1 ready: waiting for it")
	})

	t.Run("waits for the Deployment itself", func(t *testing.T) {
		_, err := runMySQL(t, PhaseVerify, nil, crds...)
		require.ErrorContains(t, err, "the Percona Operator for MySQL isn't running yet: no operator Deployment yet: ")
	})
}

// mysqlPolicies evaluates the mysql addon's resources/policies.cue expression expr, as its template does.
func mysqlPolicies(t *testing.T, expr string) []map[string]interface{} {
	t.Helper()
	src, err := os.ReadFile(filepath.Join(catalogRoot, "experimental", "addons", "mysql", "resources", "policies.cue"))
	require.NoError(t, err)
	ctx := cuecontext.New()
	file := ctx.CompileBytes(src)
	require.NoError(t, file.Err())
	v := ctx.CompileString(expr, cue.Scope(file))
	require.NoError(t, v.Err())
	var out []map[string]interface{}
	require.NoError(t, v.Decode(&out))
	return out
}

var mysqlCELEnv = func() *cel.Env {
	set, err := environment.MustBaseEnvSet(version.MajorMinor(1, 33)).Extend(environment.VersionedOptions{
		IntroducedVersion: version.MajorMinor(1, 0),
		EnvOptions: []cel.EnvOption{
			cel.Variable("object", cel.DynType),
			cel.Variable("oldObject", cel.DynType),
			cel.Variable("params", cel.DynType),
		},
	})
	if err != nil {
		panic(err)
	}
	env, err := set.Env(environment.StoredExpressions)
	if err != nil {
		panic(err)
	}
	return env
}()

// mysqlCEL evaluates a policy expression as the API server does, within its cost limit per expression.
func mysqlCEL(t *testing.T, expr string, act map[string]interface{}) interface{} {
	t.Helper()
	ast, iss := mysqlCELEnv.Compile(expr)
	require.NoError(t, iss.Err(), "compile %q", expr)
	prg, err := mysqlCELEnv.Program(ast, cel.CostLimit(celconfig.PerCallLimit), cel.CostTracking(&library.CostEstimator{}))
	require.NoError(t, err)
	out, _, err := prg.Eval(act)
	require.NoError(t, err, "eval %q", expr)
	return out.Value()
}

// mysqlAdmission returns the named kind's spec from objs, by object name.
func mysqlAdmission(t *testing.T, objs []map[string]interface{}, kind, name string) map[string]interface{} {
	t.Helper()
	for _, o := range objs {
		if o["kind"] == kind && o["metadata"].(map[string]interface{})["name"] == name {
			return o["spec"].(map[string]interface{})
		}
	}
	t.Fatalf("no %s %s", kind, name)
	return nil
}

func TestMySQLDeletionProtection(t *testing.T) {
	objs := mysqlPolicies(t, "#DeletionProtection.out")
	require.Len(t, objs, 2)
	spec := mysqlAdmission(t, objs, "ValidatingAdmissionPolicy", "mysql-deletion-protection")

	t.Run("fails closed over deleting a PerconaServerMySQL alone, in every namespace", func(t *testing.T) {
		require.Equal(t, "Fail", spec["failurePolicy"])
		require.Equal(t, []interface{}{map[string]interface{}{
			"apiGroups": []interface{}{"ps.percona.com"}, "apiVersions": []interface{}{"*"}, "resources": []interface{}{"perconaservermysqls"},
			"operations": []interface{}{"DELETE"},
		}}, spec["matchConstraints"].(map[string]interface{})["resourceRules"])
		require.Equal(t, map[string]interface{}{"policyName": "mysql-deletion-protection", "validationActions": []interface{}{"Deny"}},
			mysqlAdmission(t, objs, "ValidatingAdmissionPolicyBinding", "mysql-deletion-protection"))
	})

	v := spec["validations"].([]interface{})
	require.Len(t, v, 1)
	rule := v[0].(map[string]interface{})
	del := func(labels map[string]interface{}) map[string]interface{} {
		meta := map[string]interface{}{"name": "shop-db", "namespace": "payments"}
		if labels != nil {
			meta["labels"] = labels
		}
		return map[string]interface{}{"object": nil, "params": nil, "oldObject": map[string]interface{}{"metadata": meta}}
	}
	for name, c := range map[string]struct {
		labels map[string]interface{}
		allow  bool
	}{
		"refuses a protected cluster":                       {map[string]interface{}{"mysql.oam.dev/deletion-protection": "true"}, false},
		"allows one whose protection is off":                {map[string]interface{}{"mysql.oam.dev/deletion-protection": "false"}, true},
		"allows one with other labels, as made by hand":     {map[string]interface{}{"team": "shop"}, true},
		"allows one with no labels at all, as made by hand": {nil, true},
	} {
		t.Run(name, func(t *testing.T) {
			require.Equal(t, c.allow, mysqlCEL(t, rule["expression"].(string), del(c.labels)))
		})
	}

	t.Run("names the cluster and how to delete it", func(t *testing.T) {
		require.Equal(t, "PerconaServerMySQL payments/shop-db is protected from deletion, as deleting it stops the database for every application that uses it. "+
			"Set deletionProtection=false on its cluster component and apply that on its own, then delete it",
			mysqlCEL(t, rule["messageExpression"].(string), del(map[string]interface{}{"mysql.oam.dev/deletion-protection": "true"})))
	})
}

func TestMySQLInUse(t *testing.T) {
	objs := mysqlPolicies(t, `(#InUse & {marker: "mysql-in-use", namespace: "mysql-system", namespaces: ["mysql", "payments"]}).out`)
	require.Len(t, objs, 3)
	spec := mysqlAdmission(t, objs, "ValidatingAdmissionPolicy", "mysql-in-use")

	t.Run("fails closed over the marker's deletion alone, taking each cluster as a parameter", func(t *testing.T) {
		require.Equal(t, "Fail", spec["failurePolicy"])
		require.Equal(t, map[string]interface{}{"apiVersion": "ps.percona.com/v1", "kind": "PerconaServerMySQL"}, spec["paramKind"])
		require.Equal(t, []interface{}{map[string]interface{}{
			"apiGroups": []interface{}{""}, "apiVersions": []interface{}{"v1"}, "resources": []interface{}{"configmaps"},
			"operations": []interface{}{"DELETE"}, "resourceNames": []interface{}{"mysql-in-use"},
		}}, spec["matchConstraints"].(map[string]interface{})["resourceRules"])
	})

	t.Run("refuses once per cluster found, naming it and what to do", func(t *testing.T) {
		v := spec["validations"].([]interface{})
		require.Len(t, v, 1)
		rule := v[0].(map[string]interface{})
		act := map[string]interface{}{
			"object": nil, "oldObject": map[string]interface{}{"metadata": map[string]interface{}{"name": "mysql-in-use", "namespace": "mysql-system"}},
			"params": map[string]interface{}{"metadata": map[string]interface{}{"name": "shop-db", "namespace": "payments"}},
		}
		require.Equal(t, false, mysqlCEL(t, rule["expression"].(string), act))
		require.Equal(t, "PerconaServerMySQL payments/shop-db exists: the mysql addon runs the operator that manages it, and only the operator can shut it down cleanly. "+
			"Delete the MySQL clusters first, then disable again", mysqlCEL(t, rule["messageExpression"].(string), act))
	})

	t.Run("a binding per namespace, reading that namespace, for the marker's namespace", func(t *testing.T) {
		for _, ns := range []string{"mysql", "payments"} {
			require.Equal(t, map[string]interface{}{
				"policyName":        "mysql-in-use",
				"validationActions": []interface{}{"Deny"},
				"paramRef":          map[string]interface{}{"namespace": ns, "selector": map[string]interface{}{}, "parameterNotFoundAction": "Allow"},
				"matchResources":    map[string]interface{}{"namespaceSelector": map[string]interface{}{"matchLabels": map[string]interface{}{"kubernetes.io/metadata.name": "mysql-system"}}},
			}, mysqlAdmission(t, objs, "ValidatingAdmissionPolicyBinding", "mysql-in-use-"+ns))
		}
	})
}
