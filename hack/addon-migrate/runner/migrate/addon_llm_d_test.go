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
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
)

const (
	llmdPools      = "inferencepools.inference.networking.k8s.io"
	llmdObjectives = "inferenceobjectives.llm-d.ai"
	llmdRewrites   = "inferencemodelrewrites.llm-d.ai"
)

var llmdCRDNames = []interface{}{llmdPools, llmdObjectives, llmdRewrites}

// llmdServed is what the addon's verify Job is given at version 1.1.0 with crds=install.
var llmdServed = []interface{}{
	map[string]interface{}{"name": llmdPools, "version": "v1", "bundle": map[string]interface{}{"annotation": "inference.networking.k8s.io/bundle-version", "value": "v1.6.2"}},
	map[string]interface{}{"name": llmdObjectives, "version": "v1alpha2", "bundle": map[string]interface{}{"annotation": "llm-d.ai/bundle-version", "value": "v1.1.0"}},
	map[string]interface{}{"name": llmdRewrites, "version": "v1alpha2", "bundle": map[string]interface{}{"annotation": "llm-d.ai/bundle-version", "value": "v1.1.0"}},
}

// llmdClient is a cluster that reads CustomResourceDefinitions as the API server does: the kube provider reads an
// object with no namespace in default, which a cluster-scoped read ignores and the fake client doesn't.
func llmdClient(objs ...client.Object) client.Client {
	return interceptor.NewClient(fake.NewClientBuilder().WithObjects(objs...).Build(), interceptor.Funcs{
		Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
			if obj.GetObjectKind().GroupVersionKind().Kind == "CustomResourceDefinition" {
				key.Namespace = ""
			}
			return c.Get(ctx, key, obj, opts...)
		},
	})
}

// runLLMD runs one of the llm-d addon's checks as its Job runs it, against a cluster holding objs.
func runLLMD(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := llmdClient(append([]client.Object{migrations(OwnName("llm-d"), "llm-d", Format, addonEntries(t, "llm-d"))}, objs...)...)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "vela-system", "installWith": "vela"}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "llm-d", Phase: phase, Context: c,
		Timeout: 20 * time.Second, Out: out,
	})
	return out.String(), err
}

// llmdCRD is a CustomResourceDefinition as the API server serves it, established and serving versions.
func llmdCRD(name string, labels, annotations map[string]string, versions ...string) *unstructured.Unstructured {
	vs := []interface{}{}
	for i, v := range versions {
		vs = append(vs, map[string]interface{}{"name": v, "served": true, "storage": i == len(versions)-1})
	}
	crd := &unstructured.Unstructured{Object: map[string]interface{}{
		"apiVersion": "apiextensions.k8s.io/v1",
		"kind":       "CustomResourceDefinition",
		"spec":       map[string]interface{}{"versions": vs},
		"status":     map[string]interface{}{"conditions": []interface{}{map[string]interface{}{"type": "Established", "status": "True"}}},
	}}
	crd.SetName(name)
	crd.SetLabels(labels)
	crd.SetAnnotations(annotations)
	return crd
}

var llmdOurs = map[string]string{"addons.oam.dev/llm-d": "llm-d"}

// llmdInstalled is the three CRDs as the addon's Job leaves them at 1.1.0.
func llmdInstalled() []client.Object {
	return []client.Object{
		llmdCRD(llmdPools, llmdOurs, map[string]string{"inference.networking.k8s.io/bundle-version": "v1.6.2"}, "v1"),
		llmdCRD(llmdObjectives, llmdOurs, map[string]string{"llm-d.ai/bundle-version": "v1.1.0"}, "v1", "v1alpha2"),
		llmdCRD(llmdRewrites, llmdOurs, map[string]string{"llm-d.ai/bundle-version": "v1.1.0"}, "v1alpha2"),
	}
}

// TestLLMDExistingInstall runs the existing-install guard, ahead of every install.
func TestLLMDExistingInstall(t *testing.T) {
	install := map[string]interface{}{"mode": "install", "crds": llmdCRDNames}
	existing := map[string]interface{}{"mode": "existing", "crds": llmdCRDNames}

	t.Run("a cluster with none of the CRDs installs", func(t *testing.T) {
		out, err := runLLMD(t, PhaseGuard, install)
		require.NoError(t, err)
		require.Equal(t, "llm-d guard: existing-install\n", out)
	})

	t.Run("the addon's own CRDs, from an earlier install, are no obstacle", func(t *testing.T) {
		_, err := runLLMD(t, PhaseGuard, install, llmdInstalled()...)
		require.NoError(t, err)
	})

	t.Run("KServe's CRDs are refused, naming its Helm release and the way out", func(t *testing.T) {
		kserve := map[string]string{"meta.helm.sh/release-name": "kserve-llmisvc-resources", "meta.helm.sh/release-namespace": "kserve"}
		_, err := runLLMD(t, PhaseGuard, install,
			llmdCRD(llmdPools, nil, kserve, "v1"),
			llmdCRD(llmdObjectives, nil, kserve, "v1alpha2"),
		)
		require.Error(t, err)
		require.Contains(t, err.Error(), "existing-install refused: "+llmdPools+" belongs to Helm release kserve-llmisvc-resources (kserve); "+llmdObjectives+" belongs to Helm release kserve-llmisvc-resources (kserve). Nothing was changed. Enable llm-d with crds=existing")
	})

	t.Run("a CRD applied by hand is refused, saying so", func(t *testing.T) {
		_, err := runLLMD(t, PhaseGuard, install, llmdCRD(llmdRewrites, nil, nil, "v1alpha2"))
		require.Error(t, err)
		require.Contains(t, err.Error(), llmdRewrites+" belongs to no addon: applied by hand or by another tool")
	})

	t.Run("a CRD another Application applied is refused, naming it", func(t *testing.T) {
		_, err := runLLMD(t, PhaseGuard, install, llmdCRD(llmdPools, map[string]string{"app.oam.dev/name": "addon-kserve"}, nil, "v1"))
		require.Error(t, err)
		require.Contains(t, err.Error(), llmdPools+" belongs to Application addon-kserve")
	})

	t.Run("with crds=existing, another tool's CRDs are what it uses", func(t *testing.T) {
		kserve := map[string]string{"meta.helm.sh/release-name": "kserve-llmisvc-resources"}
		_, err := runLLMD(t, PhaseGuard, existing,
			llmdCRD(llmdPools, nil, kserve, "v1"),
			llmdCRD(llmdObjectives, nil, kserve, "v1alpha2"),
			llmdCRD(llmdRewrites, nil, kserve, "v1alpha2"),
		)
		require.NoError(t, err)
	})

	t.Run("with crds=existing, a missing CRD is refused, naming it", func(t *testing.T) {
		_, err := runLLMD(t, PhaseGuard, existing, llmdCRD(llmdPools, nil, nil, "v1"))
		require.Error(t, err)
		require.Contains(t, err.Error(), "crds=existing, but this cluster has no "+llmdObjectives+", "+llmdRewrites+". Nothing was changed")
	})
}

// TestLLMDCRDsReady runs the crds-ready check, after every deploy.
func TestLLMDCRDsReady(t *testing.T) {
	served := map[string]interface{}{"served": llmdServed}

	t.Run("the addon's CRDs at its release pass", func(t *testing.T) {
		out, err := runLLMD(t, PhaseVerify, served, llmdInstalled()...)
		require.NoError(t, err)
		require.Equal(t, "llm-d verify: crds-ready\n", out)
	})

	t.Run("a CRD not there yet is waited for, then named", func(t *testing.T) {
		objs := llmdInstalled()
		_, err := runLLMD(t, PhaseVerify, served, objs[0], objs[1])
		require.Error(t, err)
		require.Contains(t, err.Error(), "1 of 3 CRDs aren't ready, first "+llmdRewrites+" isn't there")
	})

	t.Run("a CRD not established is named", func(t *testing.T) {
		objs := llmdInstalled()
		pending := objs[0].(*unstructured.Unstructured)
		_ = unstructured.SetNestedSlice(pending.Object, []interface{}{map[string]interface{}{"type": "Established", "status": "False"}}, "status", "conditions")
		_, err := runLLMD(t, PhaseVerify, served, objs...)
		require.Error(t, err)
		require.Contains(t, err.Error(), llmdPools+" isn't established yet")
	})

	t.Run("an InferencePool CRD without v1 is named, as too old for the router", func(t *testing.T) {
		objs := llmdInstalled()
		objs[0] = llmdCRD(llmdPools, llmdOurs, map[string]string{"inference.networking.k8s.io/bundle-version": "v1.6.2"}, "v1alpha2")
		_, err := runLLMD(t, PhaseVerify, served, objs...)
		require.Error(t, err)
		require.Contains(t, err.Error(), llmdPools+" doesn't serve v1, which llm-d's router needs")
	})

	t.Run("CRDs from another release than the version are named, pointing at crdsURL", func(t *testing.T) {
		objs := llmdInstalled()
		objs[1] = llmdCRD(llmdObjectives, llmdOurs, map[string]string{"llm-d.ai/bundle-version": "v1.0.0"}, "v1", "v1alpha2")
		_, err := runLLMD(t, PhaseVerify, served, objs...)
		require.Error(t, err)
		require.Contains(t, err.Error(), llmdObjectives+" is from release v1.0.0, not v1.1.0: check crdsURL")
	})

	t.Run("with crds=existing the release isn't checked, only the versions served", func(t *testing.T) {
		kserve := map[string]string{"llm-d.ai/bundle-version": "v0.10.0"}
		existing := map[string]interface{}{"served": []interface{}{
			map[string]interface{}{"name": llmdPools, "version": "v1"},
			map[string]interface{}{"name": llmdObjectives, "version": "v1alpha2"},
			map[string]interface{}{"name": llmdRewrites, "version": "v1alpha2"},
		}}
		_, err := runLLMD(t, PhaseVerify, existing,
			llmdCRD(llmdPools, nil, nil, "v1"),
			llmdCRD(llmdObjectives, nil, kserve, "v1alpha2"),
			llmdCRD(llmdRewrites, nil, kserve, "v1alpha2"),
		)
		require.NoError(t, err)
	})
}
