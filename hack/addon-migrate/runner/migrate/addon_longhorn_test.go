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
	"fmt"
	"testing"
	"time"

	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

// runLonghorn runs one of the longhorn addon's checks as its Job runs it, against a cluster holding objs.
func runLonghorn(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName("longhorn"), "longhorn", Format, addonEntries(t, "longhorn"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "longhorn-system", "installWith": "flux", "release": "longhorn", "allowUninstall": false, "argoNamespace": "argocd", "version": "1.13.1"}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "longhorn", Phase: phase, Context: c,
		Timeout: 5 * time.Second, Out: out,
	})
	return out.String(), err
}

func longhornManager(namespace string, labels, annotations map[string]string) *appsv1.DaemonSet {
	l := map[string]string{"app": "longhorn-manager"}
	for k, v := range labels {
		l[k] = v
	}
	return &appsv1.DaemonSet{ObjectMeta: metav1.ObjectMeta{Name: "longhorn-manager", Namespace: namespace, Labels: l, Annotations: annotations}}
}

var longhornRelease = map[string]string{"meta.helm.sh/release-name": "longhorn"}

// TestLonghornExistingInstall runs the existing-install guard, ahead of every install.
func TestLonghornExistingInstall(t *testing.T) {
	t.Run("a cluster with no Longhorn installs", func(t *testing.T) {
		out, err := runLonghorn(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})

	t.Run("a plain helm install of the longhorn release in longhorn-system is taken over", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, nil, longhornManager("longhorn-system", nil, longhornRelease))
		require.NoError(t, err)
	})

	t.Run("an Argo CD render of the release, with no Helm annotation, is taken over", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, nil, longhornManager("longhorn-system", map[string]string{"app.kubernetes.io/instance": "longhorn"}, nil))
		require.NoError(t, err)
	})

	t.Run("the release named by releaseName is taken over", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, map[string]interface{}{"release": "storage"},
			longhornManager("longhorn-system", nil, map[string]string{"meta.helm.sh/release-name": "storage"}))
		require.NoError(t, err)
	})

	t.Run("refuses a manager from Longhorn's manifests, naming it and the ways out", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, nil, longhornManager("longhorn-system", nil, nil))
		require.EqualError(t, err, "existing-install refused: this cluster already runs a Longhorn that the longhorn addon can't take over: "+
			"DaemonSet longhorn-system/longhorn-manager. Nothing was changed. "+
			"Enable the addon with chartInstall=false to use it with the crate's definitions, or uninstall it first")
	})

	t.Run("refuses another release's manager, saying which", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, nil, longhornManager("longhorn-system", nil, map[string]string{"meta.helm.sh/release-name": "storage"}))
		require.ErrorContains(t, err, "DaemonSet longhorn-system/longhorn-manager (Helm release storage).")
	})

	t.Run("refuses the longhorn release in another namespace", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, nil, longhornManager("storage", nil, longhornRelease))
		require.ErrorContains(t, err, "DaemonSet storage/longhorn-manager (Helm release longhorn).")
	})

	t.Run("a DaemonSet that isn't Longhorn's manager is no obstacle", func(t *testing.T) {
		ds := &appsv1.DaemonSet{ObjectMeta: metav1.ObjectMeta{Name: "longhorn-manager", Namespace: "other", Labels: map[string]string{"app": "something-else"}}}
		_, err := runLonghorn(t, PhaseGuard, nil, ds)
		require.NoError(t, err)
	})
}

var (
	longhornVolumeGVK  = schema.GroupVersionKind{Group: "longhorn.io", Version: "v1beta2", Kind: "Volume"}
	longhornNodeGVK    = schema.GroupVersionKind{Group: "longhorn.io", Version: "v1beta2", Kind: "Node"}
	longhornSettingGVK = schema.GroupVersionKind{Group: "longhorn.io", Version: "v1beta2", Kind: "Setting"}
)

func longhornObject(gvk schema.GroupVersionKind, namespace, name string) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetGroupVersionKind(gvk)
	u.SetNamespace(namespace)
	u.SetName(name)
	return u
}

// TestLonghornAllowUninstall runs the allow-uninstall guard: allowUninstall=true is refused while volumes exist.
func TestLonghornAllowUninstall(t *testing.T) {
	allow := map[string]interface{}{"allowUninstall": true}

	t.Run("allowUninstall off reads no volumes and passes, with volumes present", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, nil, longhornObject(longhornVolumeGVK, "longhorn-system", "pvc-1"))
		require.NoError(t, err)
	})

	t.Run("allowUninstall on with no volumes passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, allow, longhornManager("longhorn-system", nil, longhornRelease))
		require.NoError(t, err)
	})

	t.Run("a volume in another namespace is not Longhorn's", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, allow, longhornObject(longhornVolumeGVK, "elsewhere", "pvc-1"))
		require.NoError(t, err)
	})

	t.Run("refuses allowUninstall with one volume, naming it", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, allow, longhornObject(longhornVolumeGVK, "longhorn-system", "pvc-1"))
		require.EqualError(t, err, "allow-uninstall refused: allowUninstall=true is refused while 1 Longhorn volume exists in longhorn-system (pvc-1): "+
			"uninstalling deletes every volume and its data. Nothing was changed. Delete the claims and wait for their volumes to go, then set it again")
	})

	t.Run("names the first five volumes, sorted, and counts the rest", func(t *testing.T) {
		var objs []client.Object
		for _, n := range []int{7, 3, 1, 6, 2, 5, 4} {
			objs = append(objs, longhornObject(longhornVolumeGVK, "longhorn-system", fmt.Sprintf("pvc-%d", n)))
		}
		_, err := runLonghorn(t, PhaseGuard, allow, objs...)
		require.ErrorContains(t, err, "while 7 Longhorn volumes exist in longhorn-system (pvc-1, pvc-2, pvc-3, pvc-4, pvc-5 and 2 more)")
	})
}

func argoController(labels map[string]string, image string) *appsv1.StatefulSet {
	return &appsv1.StatefulSet{
		ObjectMeta: metav1.ObjectMeta{Name: "argocd-application-controller", Namespace: "argocd", Labels: labels},
		Spec: appsv1.StatefulSetSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "application-controller", Image: image}},
		}}},
	}
}

// TestLonghornArgoVersion runs the argo-version guard: Argo CD runs a chart's pre-delete hook from 3.3.
func TestLonghornArgoVersion(t *testing.T) {
	argo := map[string]interface{}{"installWith": "argo"}

	t.Run("flux reads no Argo CD", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, nil)
		require.NoError(t, err)
	})

	t.Run("Argo CD 3.6.3 by its version label passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo, argoController(map[string]string{"app.kubernetes.io/version": "v3.6.3"}, "quay.io/argoproj/argocd:v3.6.3"))
		require.NoError(t, err)
	})

	t.Run("Argo CD 3.3.0 passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo, argoController(map[string]string{"app.kubernetes.io/version": "v3.3.0"}, ""))
		require.NoError(t, err)
	})

	t.Run("Argo CD 4.0 passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo, argoController(map[string]string{"app.kubernetes.io/version": "v4.0.1"}, ""))
		require.NoError(t, err)
	})

	t.Run("the image tag stands in for a missing label", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo, argoController(nil, "quay.io/argoproj/argocd:v3.4.2"))
		require.NoError(t, err)
	})

	t.Run("refuses Argo CD 3.2, naming the version and the ways out", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo, argoController(map[string]string{"app.kubernetes.io/version": "v3.2.9"}, ""))
		require.EqualError(t, err, "argo-version refused: installWith=argo needs Argo CD 3.3 or later, the first to run a chart's pre-delete hook, and argocd runs v3.2.9: "+
			"Longhorn's uninstall would never run, leaving its admission webhooks refusing every PVC and Node update. Nothing was changed. "+
			"Upgrade Argo CD (the argocd addon's version 9.4.0 or later), or install with flux")
	})

	t.Run("refuses Argo CD 2.14 by its image tag", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo, argoController(nil, "quay.io/argoproj/argocd:v2.14.11"))
		require.ErrorContains(t, err, "argocd runs v2.14.11")
	})

	t.Run("refuses when Argo CD isn't there", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo)
		require.ErrorContains(t, err, "installWith=argo needs Argo CD 3.3 or later in argocd, and its application controller can't be read there")
	})

	t.Run("refuses a version it can't read", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, argo, argoController(nil, "registry.example.com/argocd@sha256:abc"))
		require.ErrorContains(t, err, "the version of argocd/argocd-application-controller can't be read")
	})
}

func longhornNode(name string, conds ...[3]string) *unstructured.Unstructured {
	u := longhornObject(longhornNodeGVK, "longhorn-system", name)
	var cs []interface{}
	for _, c := range conds {
		cs = append(cs, map[string]interface{}{"type": c[0], "status": c[1], "message": c[2]})
	}
	if cs != nil {
		_ = unstructured.SetNestedSlice(u.Object, cs, "status", "conditions")
	}
	return u
}

func readyNode(name string) *unstructured.Unstructured {
	return longhornNode(name, [3]string{"Ready", "True", ""}, [3]string{"MountPropagation", "True", ""}, [3]string{"RequiredPackages", "True", ""},
		[3]string{"KernelModulesLoaded", "True", ""}, [3]string{"Schedulable", "True", ""})
}

func managerStatus(desired, ready int32) *appsv1.DaemonSet {
	ds := longhornManager("longhorn-system", nil, longhornRelease)
	ds.Status = appsv1.DaemonSetStatus{DesiredNumberScheduled: desired, NumberReady: ready}
	return ds
}

// keptVersion is the Setting an earlier install leaves behind, as its uninstall keeps Longhorn's settings.
func keptVersion(v string) *unstructured.Unstructured {
	u := longhornObject(longhornSettingGVK, "longhorn-system", "current-longhorn-version")
	u.Object["value"] = v
	return u
}

// TestLonghornKeptVersion runs the kept-version guard, which reads the version an earlier install left in Longhorn's settings.
func TestLonghornKeptVersion(t *testing.T) {
	at := func(v string) map[string]interface{} { return map[string]interface{}{"version": v} }

	t.Run("a first install, with no settings kept, passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, at("1.12.2"))
		require.NoError(t, err)
	})

	t.Run("the kept version again passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, at("1.13.1"), keptVersion("v1.13.1"))
		require.NoError(t, err)
	})

	t.Run("a newer version passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, at("1.13.1"), keptVersion("v1.12.2"))
		require.NoError(t, err)
	})

	t.Run("compares each part as a number", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, at("1.13.10"), keptVersion("v1.13.9"))
		require.NoError(t, err)
	})

	t.Run("an empty kept value passes", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, at("1.12.2"), keptVersion(""))
		require.NoError(t, err)
	})

	t.Run("refuses an older version than the settings kept, naming both", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, at("1.12.2"), keptVersion("v1.13.1"))
		require.EqualError(t, err, "kept-version refused: Longhorn's settings in longhorn-system record v1.13.1, kept from an earlier install, "+
			"and 1.12.2 is older: longhorn-manager refuses to downgrade and would not start. Nothing was changed. Install 1.13.1 or later")
	})

	t.Run("refuses an older patch", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseGuard, at("1.13.0"), keptVersion("v1.13.1"))
		require.ErrorContains(t, err, "record v1.13.1")
	})
}

// TestLonghornNodeRequirements runs the node-requirements check, after the deploy.
func TestLonghornNodeRequirements(t *testing.T) {
	t.Run("every manager ready and every node ready passes", func(t *testing.T) {
		out, err := runLonghorn(t, PhaseVerify, nil, managerStatus(2, 2), readyNode("node-a"), readyNode("node-b"))
		require.NoError(t, err)
		require.Contains(t, out, "node-requirements")
	})

	t.Run("waits for the manager DaemonSet", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseVerify, nil)
		require.ErrorContains(t, err, "no longhorn-manager DaemonSet yet")
		require.ErrorContains(t, err, "waiting for them")
	})

	t.Run("says the manager is scheduled nowhere", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(0, 0))
		require.ErrorContains(t, err, "longhorn-manager is scheduled on no node: check tolerations and nodeSelector against the nodes")
	})

	t.Run("waits for managers still starting", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(3, 1), readyNode("node-a"))
		require.ErrorContains(t, err, "longhorn-manager ready on 1 of 3 nodes")
	})

	t.Run("waits for the first node to register", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(1, 1))
		require.ErrorContains(t, err, "Longhorn has registered no node yet")
	})

	t.Run("names the first node missing a package, sorted, with Longhorn's message", func(t *testing.T) {
		bad := longhornNode("node-b", [3]string{"Ready", "True", ""}, [3]string{"MountPropagation", "True", ""},
			[3]string{"RequiredPackages", "False", "Missing packages: [nfs-common]"}, [3]string{"KernelModulesLoaded", "True", ""}, [3]string{"Schedulable", "True", ""})
		worse := longhornNode("node-c", [3]string{"Ready", "False", "manager not running"})
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(3, 3), worse, readyNode("node-a"), bad)
		require.EqualError(t, err, "node-requirements refused: 2 of 3 Longhorn nodes aren't ready, first node node-b (RequiredPackages: Missing packages: [nfs-common]). "+
			"longhornctl check preflight names what each node lacks: waiting for them")
	})

	t.Run("names the open-iscsi 2.1.12 problem when iSCSI is what's missing", func(t *testing.T) {
		n := longhornNode("node-a", [3]string{"Ready", "True", ""}, [3]string{"MountPropagation", "True", ""},
			[3]string{"RequiredPackages", "False", "Missing packages: [open-iscsi]"}, [3]string{"KernelModulesLoaded", "True", ""}, [3]string{"Schedulable", "True", ""})
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(1, 1), n)
		require.ErrorContains(t, err, "RequiredPackages: Missing packages: [open-iscsi]; if open-iscsi is installed, it must not be 2.1.12, which breaks attachment (2.1.11 or 2.1.13 and later)")
	})

	t.Run("a node Longhorn hasn't reported on yet waits", func(t *testing.T) {
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(1, 1), longhornNode("node-a"))
		require.ErrorContains(t, err, "first node node-a (no Ready condition yet)")
	})

	// Ubuntu's cloud images ship dm_crypt unloaded; only encrypted volumes need it, or cryptsetup.
	t.Run("a node lacking only what encrypted volumes need doesn't hold the install", func(t *testing.T) {
		n := longhornNode("node-a", [3]string{"Ready", "True", ""}, [3]string{"MountPropagation", "True", ""},
			[3]string{"RequiredPackages", "False", "Missing packages: [cryptsetup]"},
			[3]string{"KernelModulesLoaded", "False", "Kernel modules [dm_crypt] are not loaded"}, [3]string{"Schedulable", "True", ""})
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(1, 1), n)
		require.NoError(t, err)
	})

	t.Run("a failing condition whose message lists nothing still holds it", func(t *testing.T) {
		n := longhornNode("node-a", [3]string{"Ready", "False", "manager not running"}, [3]string{"MountPropagation", "True", ""},
			[3]string{"RequiredPackages", "True", ""}, [3]string{"KernelModulesLoaded", "True", ""}, [3]string{"Schedulable", "True", ""})
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(1, 1), n)
		require.ErrorContains(t, err, "first node node-a (Ready: manager not running)")
	})

	t.Run("a module volumes need still holds it, beside dm_crypt", func(t *testing.T) {
		n := longhornNode("node-a", [3]string{"Ready", "True", ""}, [3]string{"MountPropagation", "True", ""}, [3]string{"RequiredPackages", "True", ""},
			[3]string{"KernelModulesLoaded", "False", "Kernel modules [dm_crypt iscsi_tcp] are not loaded"}, [3]string{"Schedulable", "True", ""})
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(1, 1), n)
		require.ErrorContains(t, err, "first node node-a (KernelModulesLoaded: Kernel modules [dm_crypt iscsi_tcp] are not loaded")
	})

	t.Run("a condition outside the required ones, such as NFS, doesn't hold the install", func(t *testing.T) {
		n := readyNode("node-a")
		conds, _, _ := unstructured.NestedSlice(n.Object, "status", "conditions")
		conds = append(conds, map[string]interface{}{"type": "NFSClientInstalled", "status": "False", "message": "nfs-common missing"})
		_ = unstructured.SetNestedSlice(n.Object, conds, "status", "conditions")
		_, err := runLonghorn(t, PhaseVerify, nil, managerStatus(1, 1), n)
		require.NoError(t, err)
	})
}
