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
	"testing"
	"time"

	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	kerrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/utils/ptr"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
)

// runVelaux runs one of the velaux addon's checks as its Job runs it, against a cluster holding objs.
func runVelaux(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	return runVelauxOn(t, phase, ctx, nil, objs...)
}

// runVelauxOn is runVelaux through wrap, a client that fails as the API server can.
func runVelauxOn(t *testing.T, phase Phase, ctx map[string]interface{}, wrap func(client.Client) client.Client, objs ...client.Object) (string, error) {
	t.Helper()
	cli := fakeClient(append([]client.Object{migrations(OwnName("velaux"), "velaux", Format, addonEntries(t, "velaux"))}, objs...)...)
	if wrap != nil {
		cli = wrap(cli)
	}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "vela-system", "installWith": "vela"}
	if phase == PhaseGuard {
		c["release"] = "velaux"
	}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "velaux", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

func velauxServer(labels, annotations map[string]string) *appsv1.Deployment {
	return &appsv1.Deployment{ObjectMeta: metav1.ObjectMeta{Name: "velaux-server", Namespace: "vela-system", Labels: labels, Annotations: annotations}}
}

func velauxHelm(name string) map[string]string {
	return map[string]string{"meta.helm.sh/release-name": name, "meta.helm.sh/release-namespace": "vela-system"}
}

// TestVelauxExistingInstall runs the existing-install guard, ahead of every install.
func TestVelauxExistingInstall(t *testing.T) {
	t.Run("a cluster with no VelaUX installs", func(t *testing.T) {
		out, err := runVelaux(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})
	t.Run("the 1.x addon's VelaUX, or this one's, is taken over in place", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, nil, velauxServer(map[string]string{"app.oam.dev/name": "addon-velaux"}, nil))
		require.NoError(t, err)
	})
	t.Run("refuses the 1.x addon's own objects to Flux or Argo CD, naming the vela installer", func(t *testing.T) {
		for _, w := range []string{"flux", "argo"} {
			_, err := runVelaux(t, PhaseGuard, map[string]interface{}{"installWith": w}, velauxServer(map[string]string{"app.oam.dev/name": "addon-velaux"}, nil))
			require.EqualError(t, err, "existing-install refused: vela-system/velaux-server is still the 1.x addon's own, and 2.0.0 takes it over with the vela installer only. "+
				"Upgrade with installWith=vela first, then switch installWith to "+w+". Nothing was changed")
		}
	})
	t.Run("hands a taken-over release to Flux", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, map[string]interface{}{"installWith": "flux"}, velauxServer(map[string]string{"app.oam.dev/name": "addon-velaux"}, velauxHelm("velaux")))
		require.NoError(t, err)
	})
	t.Run("a Helm release named velaux is taken over in place", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, nil, velauxServer(nil, velauxHelm("velaux")))
		require.NoError(t, err)
	})
	t.Run("a Helm release releaseName names is taken over in place", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, map[string]interface{}{"release": "ux"}, velauxServer(nil, velauxHelm("ux")))
		require.NoError(t, err)
	})
	t.Run("refuses velaux-prerelease's VelaUX, naming the disable", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, nil, velauxServer(map[string]string{"app.oam.dev/name": "addon-velaux-prerelease"}, nil))
		require.EqualError(t, err, "existing-install refused: vela-system/velaux-server is already running, installed by the velaux-prerelease addon. "+
			"Disable it first (vela addon disable velaux-prerelease): VelaUX's records stay in its datastore, and this addon picks them up. Nothing was changed")
	})
	t.Run("refuses another Application's VelaUX", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, nil, velauxServer(map[string]string{"app.oam.dev/name": "platform"}, nil))
		require.EqualError(t, err, "existing-install refused: vela-system/velaux-server is already running, installed by the Application platform, which this addon can't take over. Remove it first. Nothing was changed")
	})
	t.Run("refuses a Helm release under another name, naming releaseName", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, nil, velauxServer(nil, velauxHelm("ux")))
		require.EqualError(t, err, "existing-install refused: vela-system/velaux-server is already running, installed by the Helm release ux. Uninstall it first, or set releaseName=ux to take it over. Nothing was changed")
	})
	t.Run("refuses when it can't read the server's Deployment, naming why", func(t *testing.T) {
		forbidden := func(cli client.Client) client.Client {
			return interceptor.NewClient(cli.(client.WithWatch), interceptor.Funcs{
				Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
					if key.Name == "velaux-server" {
						return kerrors.NewForbidden(schema.GroupResource{Group: "apps", Resource: "deployments"}, key.Name, errors.New("no access"))
					}
					return c.Get(ctx, key, obj, opts...)
				},
			})
		}
		_, err := runVelauxOn(t, PhaseGuard, nil, forbidden, velauxServer(nil, nil))
		require.ErrorContains(t, err, "existing-install refused: can't read the Deployment vela-system/velaux-server here:")
		require.ErrorContains(t, err, "forbidden")
	})
	t.Run("refuses one applied by hand", func(t *testing.T) {
		_, err := runVelaux(t, PhaseGuard, nil, velauxServer(nil, nil))
		require.EqualError(t, err, "existing-install refused: vela-system/velaux-server is already running, installed by something other than KubeVela or Helm. Delete it first. Nothing was changed")
	})
}

func velauxPod(name string, waiting string) *corev1.Pod {
	p := &corev1.Pod{ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: "vela-system", Labels: map[string]string{"app.oam.dev/component": "velaux-server"}}}
	if waiting != "" {
		p.Status.ContainerStatuses = []corev1.ContainerStatus{{State: corev1.ContainerState{Waiting: &corev1.ContainerStateWaiting{Reason: waiting}}}}
	}
	return p
}

func rolledOut(want, updated, ready int32) *appsv1.Deployment {
	d := velauxServer(nil, nil)
	d.Spec.Replicas = ptr.To(want)
	d.Status.UpdatedReplicas, d.Status.ReadyReplicas = updated, ready
	return d
}

// TestVelauxServerReady runs the server-ready check, after every deploy.
func TestVelauxServerReady(t *testing.T) {
	t.Run("passes once every replica is ready on the new template", func(t *testing.T) {
		_, err := runVelaux(t, PhaseVerify, nil, rolledOut(2, 2, 2), velauxPod("velaux-server-a", ""))
		require.NoError(t, err)
	})
	t.Run("waits for replicas still on the old template", func(t *testing.T) {
		_, err := runVelaux(t, PhaseVerify, nil, rolledOut(2, 1, 2))
		require.EqualError(t, err, "server-ready refused: VelaUX isn't serving yet: 0 of 2 replicas ready: waiting for it")
	})
	t.Run("names what a waiting pod is waiting on", func(t *testing.T) {
		_, err := runVelaux(t, PhaseVerify, nil, rolledOut(1, 1, 0), velauxPod("velaux-server-a", "ImagePullBackOff"))
		require.EqualError(t, err, "server-ready refused: VelaUX isn't serving yet: 0 of 1 replicas ready, pod velaux-server-a ImagePullBackOff: waiting for it")
	})
	t.Run("waits for the Deployment itself", func(t *testing.T) {
		_, err := runVelaux(t, PhaseVerify, nil)
		require.ErrorContains(t, err, "server-ready refused: VelaUX isn't serving yet: no Deployment vela-system/velaux-server yet:")
	})
	t.Run("pods of anything else are not VelaUX's", func(t *testing.T) {
		other := velauxPod("other", "CrashLoopBackOff")
		other.Labels = map[string]string{"app.oam.dev/component": "dex"}
		_, err := runVelaux(t, PhaseVerify, nil, rolledOut(1, 1, 0), other)
		require.EqualError(t, err, "server-ready refused: VelaUX isn't serving yet: 0 of 1 replicas ready: waiting for it")
	})
}
