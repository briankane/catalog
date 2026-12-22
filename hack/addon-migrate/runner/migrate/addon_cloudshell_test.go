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
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	kerrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/utils/ptr"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
)

const (
	cloudshellOperator = "cloudshell-operator-cloudtty-controller-manager"
	cloudshellCRD      = "cloudshells.cloudshell.cloudtty.io"
	cloudshellImage    = "ghcr.io/cloudtty/cloudshell-operator:v0.5.0"
)

// runCloudshell runs one of the cloudshell addon's checks as its Job runs it, through wrap when set, against a cluster
// holding objs.
func runCloudshell(t *testing.T, phase Phase, ctx map[string]interface{}, wrap func(client.Client) client.Client, objs ...client.Object) (string, error) {
	t.Helper()
	var cli client.Client = cloudshellClusterScoped{fakeClient(append([]client.Object{migrations(OwnName("cloudshell"), "cloudshell", Format, addonEntries(t, "cloudshell"))}, objs...)...)}
	if wrap != nil {
		cli = wrap(cli)
	}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "vela-system", "installWith": "vela", "deployment": cloudshellOperator}
	if phase == PhaseGuard {
		c["release"] = "cloudshell-operator"
	} else {
		c["crd"] = cloudshellCRD
	}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "cloudshell", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// cloudshellClusterScoped reads a CRD as the API server does, ignoring the namespace kube.#Read always sends.
type cloudshellClusterScoped struct{ client.Client }

func (c cloudshellClusterScoped) Get(ctx context.Context, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
	if obj.GetObjectKind().GroupVersionKind().Kind == "CustomResourceDefinition" {
		key.Namespace = ""
	}
	return c.Client.Get(ctx, key, obj, opts...)
}

func cloudtty(namespace, name, image string, labels, annotations map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: labels, Annotations: annotations},
		Spec: appsv1.DeploymentSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "manager", Image: image}},
		}}},
	}
}

func cloudshellHelm(name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": "vela-system"}
}

var addonCloudshell = map[string]string{"app.oam.dev/name": "addon-cloudshell"}

// TestCloudshellExistingInstall runs the existing-install guard, ahead of every install.
func TestCloudshellExistingInstall(t *testing.T) {
	t.Run("a cluster with no cloudtty operator installs", func(t *testing.T) {
		out, err := runCloudshell(t, PhaseGuard, nil, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})
	t.Run("the 0.0.x addon's operator, or this one's, is taken over in place", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("vela-system", cloudshellOperator, cloudshellImage, addonCloudshell, cloudshellHelm("cloudshell-operator")))
		require.NoError(t, err)
	})
	t.Run("this addon's operator on Argo CD, with no Helm release, is no obstacle", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("vela-system", cloudshellOperator, cloudshellImage, addonCloudshell, nil))
		require.NoError(t, err)
	})
	t.Run("lets be the release that releaseName takes over", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, map[string]interface{}{"release": "tty"}, nil, cloudtty("vela-system", cloudshellOperator, cloudshellImage, nil, cloudshellHelm("tty")))
		require.NoError(t, err)
	})
	t.Run("refuses a Helm release under another name, naming it and the ways out", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("vela-system", cloudshellOperator, cloudshellImage, nil, cloudshellHelm("tty")))
		require.EqualError(t, err, "existing-install refused: this cluster already runs a cloudtty operator that the cloudshell addon can't take over: "+
			"Deployment vela-system/"+cloudshellOperator+" (Helm release tty). Nothing was changed. "+
			"Remove it first, or set releaseName to the Helm release in vela-system to take it over")
	})
	t.Run("refuses another Application's operator, naming it", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("vela-system", cloudshellOperator, cloudshellImage, map[string]string{"app.oam.dev/name": "platform"}, nil))
		require.ErrorContains(t, err, "Deployment vela-system/"+cloudshellOperator+" (Application platform). Nothing was changed.")
	})
	t.Run("refuses another Application's operator under this addon's release name", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("vela-system", cloudshellOperator, cloudshellImage, map[string]string{"app.oam.dev/name": "platform"}, cloudshellHelm("cloudshell-operator")))
		require.ErrorContains(t, err, "Deployment vela-system/"+cloudshellOperator+" (Application platform). Nothing was changed.")
	})
	t.Run("refuses an operator in another namespace, even one of this addon's release name", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("cloudtty-system", "cloudshell-cloudtty-controller-manager", cloudshellImage, nil, map[string]string{"meta.helm.sh/release-name": "cloudshell"}))
		require.ErrorContains(t, err, "Deployment cloudtty-system/cloudshell-cloudtty-controller-manager (Helm release cloudshell).")
	})
	t.Run("finds an operator under another name by its image", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("tools", "tty", "registry.example.com/cloudtty/cloudshell-operator@sha256:abc", nil, nil))
		require.ErrorContains(t, err, "Deployment tools/tty. Nothing was changed.")
	})
	t.Run("finds an operator by its chart's name, whatever its image", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("tools", "tty-cloudtty-controller-manager", "registry.example.com/tty/manager:v1", nil, nil))
		require.ErrorContains(t, err, "Deployment tools/tty-cloudtty-controller-manager.")
	})
	t.Run("looks only at the operator, not the terminals it runs", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("vela-system", "cloudshell-admin", "oamdev/cloudshell:v1.12.0", nil, nil))
		require.NoError(t, err)
	})
	t.Run("names every operator it found", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseGuard, nil, nil, cloudtty("a", "tty", cloudshellImage, nil, nil), cloudtty("b", "tty", cloudshellImage, nil, nil))
		require.ErrorContains(t, err, "Deployment a/tty, Deployment b/tty.")
	})
	t.Run("refuses when it can't list Deployments, naming why", func(t *testing.T) {
		forbidden := func(cli client.Client) client.Client {
			return interceptor.NewClient(cli.(cloudshellClusterScoped).Client.(client.WithWatch), interceptor.Funcs{
				List: func(ctx context.Context, c client.WithWatch, list client.ObjectList, opts ...client.ListOption) error {
					// The kube provider lists into an UnstructuredList whose kind is the item's.
					if gvk := list.GetObjectKind().GroupVersionKind(); gvk.Group == "apps" && strings.HasPrefix(gvk.Kind, "Deployment") {
						return kerrors.NewForbidden(schema.GroupResource{Group: "apps", Resource: "deployments"}, "", errors.New("no access"))
					}
					return c.List(ctx, list, opts...)
				},
			})
		}
		_, err := runCloudshell(t, PhaseGuard, nil, forbidden)
		require.ErrorContains(t, err, "existing-install refused: can't list the Deployments here:")
	})
}

func cloudshellCRDObj(established bool) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("apiextensions.k8s.io/v1")
	u.SetKind("CustomResourceDefinition")
	u.SetName(cloudshellCRD)
	if established {
		_ = unstructured.SetNestedSlice(u.Object, []interface{}{map[string]interface{}{"type": "Established", "status": "True"}}, "status", "conditions")
	}
	return u
}

func cloudshellRolledOut(want, updated, ready int32) *appsv1.Deployment {
	d := cloudtty("vela-system", cloudshellOperator, cloudshellImage, nil, nil)
	d.Spec.Replicas = ptr.To(want)
	d.Status.UpdatedReplicas, d.Status.ReadyReplicas = updated, ready
	return d
}

func cloudshellPod(name, waiting string) *corev1.Pod {
	p := &corev1.Pod{ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: "vela-system", Labels: map[string]string{"control-plane": cloudshellOperator}}}
	if waiting != "" {
		p.Status.ContainerStatuses = []corev1.ContainerStatus{{State: corev1.ContainerState{Waiting: &corev1.ContainerStateWaiting{Reason: waiting}}}}
	}
	return p
}

// TestCloudshellOperatorReady runs the operator-ready check, after every deploy.
func TestCloudshellOperatorReady(t *testing.T) {
	t.Run("passes once the CRD is established and the operator ready on the new template", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseVerify, nil, nil, cloudshellCRDObj(true), cloudshellRolledOut(1, 1, 1), cloudshellPod("op", ""))
		require.NoError(t, err)
	})
	t.Run("waits for the CRD", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseVerify, nil, nil, cloudshellCRDObj(false), cloudshellRolledOut(1, 1, 1))
		require.EqualError(t, err, "operator-ready refused: the cloudtty operator isn't running yet: CRD "+cloudshellCRD+" isn't established yet: waiting for it")
	})
	t.Run("waits for a replica still on the old template", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseVerify, nil, nil, cloudshellCRDObj(true), cloudshellRolledOut(2, 1, 2))
		require.EqualError(t, err, "operator-ready refused: the cloudtty operator isn't running yet: 0 of 2 ready: waiting for it")
	})
	t.Run("names what a waiting pod is waiting on", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseVerify, nil, nil, cloudshellCRDObj(true), cloudshellRolledOut(1, 1, 0), cloudshellPod("op", "ImagePullBackOff"))
		require.EqualError(t, err, "operator-ready refused: the cloudtty operator isn't running yet: 0 of 1 ready, pod op ImagePullBackOff: waiting for it")
	})
	t.Run("the terminals' pods are not the operator's", func(t *testing.T) {
		term := cloudshellPod("cloudshell-admin", "ErrImagePull")
		term.Labels = map[string]string{"job-name": "cloudshell-admin"}
		_, err := runCloudshell(t, PhaseVerify, nil, nil, cloudshellCRDObj(true), cloudshellRolledOut(1, 1, 0), term)
		require.EqualError(t, err, "operator-ready refused: the cloudtty operator isn't running yet: 0 of 1 ready: waiting for it")
	})
	t.Run("waits for the Deployment itself", func(t *testing.T) {
		_, err := runCloudshell(t, PhaseVerify, nil, nil, cloudshellCRDObj(true))
		require.ErrorContains(t, err, "the cloudtty operator isn't running yet: no Deployment vela-system/"+cloudshellOperator+" yet:")
	})
}
