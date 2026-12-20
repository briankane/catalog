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

package karmada

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	"math/big"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	authv1 "k8s.io/api/authentication/v1"
	certv1 "k8s.io/api/certificates/v1"
	corev1 "k8s.io/api/core/v1"
	rbacv1 "k8s.io/api/rbac/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
	dynamicfake "k8s.io/client-go/dynamic/fake"
	"k8s.io/client-go/kubernetes/fake"
	k8stesting "k8s.io/client-go/testing"
)

// world is a hub and a control plane, each a fake, with the registrar between them.
type world struct {
	t      *testing.T
	now    time.Time
	hub    *fake.Clientset
	hubDyn *dynamicfake.FakeDynamicClient
	kube   *fake.Clientset
	dyn    *dynamicfake.FakeDynamicClient
	reg    *Registrar
	out    *bytes.Buffer
	minted int
}

func dynClient(objs ...runtime.Object) *dynamicfake.FakeDynamicClient {
	return dynamicfake.NewSimpleDynamicClientWithCustomListKinds(runtime.NewScheme(), map[schema.GroupVersionResource]string{
		clustersGVR: "ClusterList",
		crdGVR:      "CustomResourceDefinitionList",
		guardrailKinds["admissionregistration.k8s.io/v1/ValidatingAdmissionPolicy"]:        "ValidatingAdmissionPolicyList",
		guardrailKinds["admissionregistration.k8s.io/v1/ValidatingAdmissionPolicyBinding"]: "ValidatingAdmissionPolicyBindingList",
		guardrailKinds["config.karmada.io/v1alpha1/ResourceInterpreterCustomization"]:      "ResourceInterpreterCustomizationList",
	}, objs...)
}

func newWorld(t *testing.T, hubObjs ...runtime.Object) *world {
	w := &world{t: t, now: time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC), out: &bytes.Buffer{}}
	base := []runtime.Object{
		&corev1.Secret{ObjectMeta: metav1.ObjectMeta{Name: "karmada-admin-config", Namespace: "karmada-system"}, Data: map[string][]byte{"karmada.config": []byte("admin")}},
		&corev1.Secret{ObjectMeta: metav1.ObjectMeta{Name: "karmada", Namespace: "vela-system"}},
		&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "karmada-registrar", Namespace: "karmada-system"}},
		&corev1.Service{ObjectMeta: metav1.ObjectMeta{Name: "karmada-apiserver", Namespace: "karmada-system"}, Spec: corev1.ServiceSpec{Type: corev1.ServiceTypeLoadBalancer}},
		guardrails(vap("karmada-pull-only"), vap("karmada-placement")),
	}
	w.hub = fake.NewSimpleClientset(append(base, hubObjs...)...)
	w.hubDyn = dynClient(&unstructured.Unstructured{Object: map[string]interface{}{
		"apiVersion": "apiextensions.k8s.io/v1", "kind": "CustomResourceDefinition",
		"metadata": map[string]interface{}{"name": ApplicationCRD, "resourceVersion": "7", "uid": "hub-uid"},
		"spec":     map[string]interface{}{"group": "core.oam.dev", "names": map[string]interface{}{"kind": "Application"}},
		"status":   map[string]interface{}{"acceptedNames": map[string]interface{}{"kind": "Application"}},
	}})
	w.kube = fake.NewSimpleClientset()
	w.kube.PrependReactor("create", "serviceaccounts", func(a k8stesting.Action) (bool, runtime.Object, error) {
		if a.GetSubresource() != "token" {
			return false, nil, nil
		}
		w.minted++
		return true, &authv1.TokenRequest{Status: authv1.TokenRequestStatus{Token: "minted-token"}}, nil
	})
	w.dyn = dynClient()
	w.reg = &Registrar{
		Hub: w.hub, HubDynamic: w.hubDyn, Namespace: "karmada-system", ControlPlane: "karmada", Cluster: "karmada",
		MemberHost: "172.18.0.2", KubeVelaTTL: time.Hour, AgentTTL: 24 * time.Hour,
		Connect: func(context.Context, []byte) (*Karmada, error) {
			return &Karmada{Kube: w.kube, Dynamic: w.dyn, CA: []byte("CA PEM"), NotAfter: w.now.Add(300 * 24 * time.Hour)}, nil
		},
		Now: func() time.Time { return w.now },
		Out: w.out,
	}
	return w
}

func (w *world) sync() {
	w.t.Helper()
	require.NoError(w.t, w.reg.Sync(context.Background()))
}

func grant(name string, labels map[string]string, namespaces ...string) runtime.Object {
	l, _ := json.Marshal(labels)
	n, _ := json.Marshal(namespaces)
	return &corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: "karmada-member-" + name, Namespace: "karmada-system", Labels: map[string]string{GrantLabel: "true"}},
		Data:       map[string]string{"name": name, "labels": string(l), "namespaces": string(n), "taints": "[]"},
	}
}

func joinSecret(name string) runtime.Object {
	return &corev1.Secret{ObjectMeta: metav1.ObjectMeta{Name: "karmada-join-" + name, Namespace: "karmada-system"}}
}

func (w *world) hubSecret(ns, name string) *corev1.Secret {
	s, err := w.hub.CoreV1().Secrets(ns).Get(context.Background(), name, metav1.GetOptions{})
	require.NoError(w.t, err)
	return s
}

func (w *world) hubConfigMap(name string) *corev1.ConfigMap {
	c, err := w.hub.CoreV1().ConfigMaps("karmada-system").Get(context.Background(), name, metav1.GetOptions{})
	require.NoError(w.t, err)
	return c
}

func (w *world) joinTokens() []corev1.Secret {
	l, err := w.kube.CoreV1().Secrets("kube-system").List(context.Background(), metav1.ListOptions{})
	require.NoError(w.t, err)
	var out []corev1.Secret
	for _, s := range l.Items {
		if s.Type == "bootstrap.kubernetes.io/token" {
			out = append(out, s)
		}
	}
	return out
}

// issue signs a CSR's request as the control plane's signer would, for d.
func issue(t *testing.T, csr *certv1.CertificateSigningRequest, from time.Time, d time.Duration) {
	block, _ := pem.Decode(csr.Spec.Request)
	req, err := x509.ParseCertificateRequest(block.Bytes)
	require.NoError(t, err)
	caKey, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	serial, err := rand.Int(rand.Reader, big.NewInt(1<<62))
	require.NoError(t, err)
	tpl := &x509.Certificate{SerialNumber: serial, Subject: req.Subject, NotBefore: from.Add(-5 * time.Minute), NotAfter: from.Add(d)}
	ca := &x509.Certificate{SerialNumber: big.NewInt(2), Subject: pkix.Name{CommonName: "karmada"}, NotBefore: from, NotAfter: from.Add(d), IsCA: true}
	der, err := x509.CreateCertificate(rand.Reader, tpl, ca, req.PublicKey, caKey)
	require.NoError(t, err)
	csr.Status.Certificate = pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})
}

func TestRegistrarRegistersTheControlPlaneWithKubeVela(t *testing.T) {
	w := newWorld(t)
	w.sync()

	s := w.hubSecret("vela-system", "karmada")
	require.Equal(t, "ServiceAccountToken", s.Labels["cluster.core.oam.dev/cluster-credential-type"])
	require.Equal(t, "https://karmada-apiserver.karmada-system.svc.cluster.local:5443", string(s.Data["endpoint"]))
	require.Equal(t, "CA PEM", string(s.Data["ca.crt"]))
	require.Equal(t, "minted-token", string(s.Data["token"]))
	require.Equal(t, 1, w.minted)

	crb, err := w.kube.RbacV1().ClusterRoleBindings().Get(context.Background(), "kubevela", metav1.GetOptions{})
	require.NoError(t, err)
	require.Equal(t, "cluster-admin", crb.RoleRef.Name)
	require.Equal(t, "kube-system", crb.Subjects[0].Namespace)

	t.Run("mints no new token until four fifths of the last one's life have passed", func(t *testing.T) {
		w.now = w.now.Add(47 * time.Minute)
		w.sync()
		require.Equal(t, 1, w.minted)
		w.now = w.now.Add(2 * time.Minute)
		w.sync()
		require.Equal(t, 2, w.minted)
	})
}

func TestRegistrarWaitsForTheOperator(t *testing.T) {
	w := newWorld(t)
	require.NoError(t, w.hub.CoreV1().Secrets("karmada-system").Delete(context.Background(), "karmada-admin-config", metav1.DeleteOptions{}))
	w.sync()
	cm := w.hubConfigMap("karmada-registrar")
	require.Equal(t, "Waiting", cm.Data["state"])
	require.Contains(t, cm.Data["message"], "waiting for the operator to write karmada-admin-config")
	require.Equal(t, 0, w.minted)
}

func TestRegistrarJoinsAGrantedMember(t *testing.T) {
	w := newWorld(t, grant("m1", map[string]string{"region": "eu"}, "team-a"), joinSecret("m1"))
	w.sync()
	ctx := context.Background()

	// The agent's RBAC, as upstream's register writes it, for the member alone.
	cr, err := w.kube.RbacV1().ClusterRoles().Get(ctx, "system:karmada:m1:agent", metav1.GetOptions{})
	require.NoError(t, err)
	require.Equal(t, []string{"m1"}, cr.Rules[0].ResourceNames)
	for _, rule := range cr.Rules {
		require.NotContains(t, rule.Verbs, "*")
		require.NotContains(t, rule.Resources, "secrets")
	}
	work, err := w.kube.RbacV1().RoleBindings("karmada-es-m1").Get(ctx, "system:karmada:m1:agent-work", metav1.GetOptions{})
	require.NoError(t, err)
	require.Equal(t, "system:karmada:agent:m1", work.Subjects[0].Name)
	// The agent only reads karmada-cluster, which it can't create.
	_, err = w.kube.CoreV1().Namespaces().Get(ctx, "karmada-cluster", metav1.GetOptions{})
	require.NoError(t, err)
	join, err := w.kube.RbacV1().ClusterRoles().Get(ctx, "karmada:join:m1", metav1.GetOptions{})
	require.NoError(t, err)
	require.Equal(t, []string{"certificatesigningrequests"}, join.Rules[0].Resources)
	require.ElementsMatch(t, []string{"create", "get"}, join.Rules[0].Verbs)
	jb, err := w.kube.RbacV1().ClusterRoleBindings().Get(ctx, "karmada:join:m1", metav1.GetOptions{})
	require.NoError(t, err)
	require.Equal(t, rbacGroup("system:bootstrappers:karmada:m1"), jb.Subjects[0])

	// A one-hour token, for authentication alone, in the member's group.
	toks := w.joinTokens()
	require.Len(t, toks, 1)
	tok := toks[0]
	id := string(tok.Data["token-id"])
	require.Len(t, id, 6)
	require.Len(t, string(tok.Data["token-secret"]), 16)
	require.Equal(t, w.now.Add(time.Hour).Format(time.RFC3339), string(tok.Data["expiration"]))
	require.Equal(t, "true", string(tok.Data["usage-bootstrap-authentication"]))
	require.NotContains(t, tok.Data, "usage-bootstrap-signing")
	require.Equal(t, "system:bootstrappers:karmada:m1", string(tok.Data["auth-extra-groups"]))

	js := w.hubSecret("karmada-system", "karmada-join-m1")
	require.Equal(t, id+"."+string(tok.Data["token-secret"]), string(js.Data["token"]))
	require.Equal(t, "CA PEM", string(js.Data["ca.crt"]))
	require.Equal(t, "https://172.18.0.2:5443", string(js.Data["server"]))
	require.Equal(t, "24h0m0s", string(js.Data["certificate-ttl"]))
	require.Equal(t, "WaitingForMember", w.hubConfigMap("karmada-member-m1").Annotations[StateAnnotation])

	// The placement the namespace is granted.
	pc, err := w.kube.CoreV1().ConfigMaps("team-a").Get(ctx, PlacementConfigMap, metav1.GetOptions{})
	require.NoError(t, err)
	require.Equal(t, "m1", pc.Data["clusters"])

	t.Run("keeps one live token while the member waits", func(t *testing.T) {
		w.sync()
		require.Len(t, w.joinTokens(), 1)
	})

	t.Run("approves the member's join, keeping its token for the register step to read the certificate with", func(t *testing.T) {
		csr := joinCSR(t)
		csr.Name = "karmada-agent-m1-" + id
		csr.Spec.Username = "system:bootstrap:" + id
		_, err := w.kube.CertificatesV1().CertificateSigningRequests().Create(ctx, csr, metav1.CreateOptions{})
		require.NoError(t, err)
		w.sync()
		got, err := w.kube.CertificatesV1().CertificateSigningRequests().Get(ctx, csr.Name, metav1.GetOptions{})
		require.NoError(t, err)
		require.Equal(t, certv1.CertificateApproved, got.Status.Conditions[0].Type)
		require.Len(t, w.joinTokens(), 1)

		// The signer issues it; the registrar notes when it runs out, and issues no token until then.
		issue(t, got, w.now, 24*time.Hour)
		_, err = w.kube.CertificatesV1().CertificateSigningRequests().UpdateStatus(ctx, got, metav1.UpdateOptions{})
		require.NoError(t, err)
		w.sync()
		cm := w.hubConfigMap("karmada-member-m1")
		require.Equal(t, "Joined", cm.Annotations[StateAnnotation])
		require.Equal(t, w.now.Add(24*time.Hour).Format(time.RFC3339), cm.Annotations[NotAfterAnnotation])
		require.Len(t, w.joinTokens(), 1, "no second token while the first waits for the agent")
	})

	t.Run("sets the grant's labels on the member's Cluster, keeping Karmada's own taints", func(t *testing.T) {
		_, err := w.dyn.Resource(clustersGVR).Create(ctx, &unstructured.Unstructured{Object: map[string]interface{}{
			"apiVersion": "cluster.karmada.io/v1alpha1", "kind": "Cluster",
			"metadata": map[string]interface{}{"name": "m1"},
			"spec": map[string]interface{}{"syncMode": "Pull", "taints": []interface{}{
				map[string]interface{}{"key": "cluster.karmada.io/not-ready", "effect": "NoSchedule"},
				map[string]interface{}{"key": "someone-else", "effect": "NoSchedule"},
			}},
		}}, metav1.CreateOptions{})
		require.NoError(t, err)
		w.sync()
		c, err := w.dyn.Resource(clustersGVR).Get(ctx, "m1", metav1.GetOptions{})
		require.NoError(t, err)
		require.Equal(t, "eu", c.GetLabels()["region"])
		taints, _, _ := unstructured.NestedSlice(c.Object, "spec", "taints")
		require.Len(t, taints, 1)
		require.Equal(t, "cluster.karmada.io/not-ready", taints[0].(map[string]interface{})["key"])

		// The agent is in on its certificate, so the token goes.
		require.Empty(t, w.joinTokens())
		require.Empty(t, w.hubSecret("karmada-system", "karmada-join-m1").Data["token"])
	})

	t.Run("issues a fresh token once the agent's certificate has run out", func(t *testing.T) {
		w.now = w.now.Add(25 * time.Hour)
		w.sync()
		require.Len(t, w.joinTokens(), 1)
		require.Equal(t, "WaitingForMember", w.hubConfigMap("karmada-member-m1").Annotations[StateAnnotation])
	})

	t.Run("forgets the member once its grant goes", func(t *testing.T) {
		require.NoError(t, w.hub.CoreV1().ConfigMaps("karmada-system").Delete(ctx, "karmada-member-m1", metav1.DeleteOptions{}))
		w.sync()
		_, err := w.dyn.Resource(clustersGVR).Get(ctx, "m1", metav1.GetOptions{})
		require.Error(t, err)
		_, err = w.kube.RbacV1().ClusterRoles().Get(ctx, "system:karmada:m1:agent", metav1.GetOptions{})
		require.Error(t, err)
		_, err = w.kube.RbacV1().ClusterRoleBindings().Get(ctx, "karmada:join:m1", metav1.GetOptions{})
		require.Error(t, err)
		require.Empty(t, w.joinTokens())
		_, err = w.kube.CoreV1().ConfigMaps("team-a").Get(ctx, PlacementConfigMap, metav1.GetOptions{})
		require.Error(t, err)
	})
}

func TestRegistrarDeniesForgedJoins(t *testing.T) {
	w := newWorld(t, grant("m1", nil, "team-a"), joinSecret("m1"), grant("m2", nil), joinSecret("m2"))
	w.sync()
	ctx := context.Background()
	ids := map[string]string{}
	for _, s := range w.joinTokens() {
		ids[s.Labels[MemberLabel]] = string(s.Data["token-id"])
	}
	require.Len(t, ids, 2)

	forge := func(name, user, group, cn string) *certv1.CertificateSigningRequest {
		c := joinCSR(t)
		c.Name, c.Spec.Username = name, user
		c.Spec.Groups = []string{"system:bootstrappers", group}
		c.Spec.Request = request(t, cn, []string{"system:karmada:agents"})
		_, err := w.kube.CertificatesV1().CertificateSigningRequests().Create(ctx, c, metav1.CreateOptions{})
		require.NoError(t, err)
		return c
	}
	admin := forge("karmada-agent-m1-"+ids["m1"], "system:bootstrap:"+ids["m1"], "system:bootstrappers:karmada:m1", "system:karmada:agent:rbac-generator")
	other := forge("karmada-agent-m2-"+ids["m2"], "system:bootstrap:"+ids["m2"], "system:bootstrappers:karmada:m2", "system:karmada:agent:m1")
	w.sync()
	for _, c := range []*certv1.CertificateSigningRequest{admin, other} {
		got, err := w.kube.CertificatesV1().CertificateSigningRequests().Get(ctx, c.Name, metav1.GetOptions{})
		require.NoError(t, err)
		require.Len(t, got.Status.Conditions, 1)
		require.Equal(t, certv1.CertificateDenied, got.Status.Conditions[0].Type)
		require.Contains(t, got.Status.Conditions[0].Message, "common name")
	}
	// Both tokens stay: a denied join uses up nothing.
	require.Len(t, w.joinTokens(), 2)
	require.True(t, strings.Contains(w.out.String(), "denied karmada-agent-m1-"))
}

func TestRegistrarCopiesTheApplicationCRD(t *testing.T) {
	w := newWorld(t)
	w.reg.Applications = true
	w.sync()
	c, err := w.dyn.Resource(crdGVR).Get(context.Background(), ApplicationCRD, metav1.GetOptions{})
	require.NoError(t, err)
	require.Equal(t, "core.oam.dev", c.Object["spec"].(map[string]interface{})["group"])
	require.Nil(t, c.Object["status"])
	require.Empty(t, c.GetUID())

	t.Run("not when Applications are off", func(t *testing.T) {
		w := newWorld(t)
		w.sync()
		_, err := w.dyn.Resource(crdGVR).Get(context.Background(), ApplicationCRD, metav1.GetOptions{})
		require.Error(t, err)
	})
}

func TestRegistrarReportsTheCertificates(t *testing.T) {
	w := newWorld(t)
	w.sync()
	cm := w.hubConfigMap("karmada-registrar")
	require.Equal(t, "Ready", cm.Data["state"])
	require.Equal(t, w.now.Add(300*24*time.Hour).Format(time.RFC3339), cm.Data["certificatesNotAfter"])
	require.Equal(t, "300", cm.Data["certificatesDaysLeft"])
	require.Equal(t, "karmada", cm.Data["registeredAs"])
}

func TestResourceName(t *testing.T) {
	require.Equal(t, "karmada-admin-config", ResourceName("karmada", "admin-config"))
	require.Equal(t, "fleet-karmada-apiserver", ResourceName("fleet", "apiserver"))
}

func rbacGroup(name string) rbacv1.Subject {
	return rbacv1.Subject{APIGroup: "rbac.authorization.k8s.io", Kind: "Group", Name: name}
}

func TestRegistrarGivesMembersTheServiceAddress(t *testing.T) {
	for _, tc := range []struct {
		svc  corev1.ServiceSpec
		want string
	}{
		{corev1.ServiceSpec{Type: corev1.ServiceTypeClusterIP}, "https://karmada-apiserver.karmada-system.svc.cluster.local:5443"},
		{corev1.ServiceSpec{Type: corev1.ServiceTypeNodePort, Ports: []corev1.ServicePort{{Port: 5443, NodePort: 31443}}}, "https://172.18.0.2:31443"},
		{corev1.ServiceSpec{Type: corev1.ServiceTypeLoadBalancer}, "https://172.18.0.2:5443"},
	} {
		t.Run(string(tc.svc.Type), func(t *testing.T) {
			w := newWorld(t, grant("m1", nil), joinSecret("m1"))
			svc, err := w.hub.CoreV1().Services("karmada-system").Get(context.Background(), "karmada-apiserver", metav1.GetOptions{})
			require.NoError(t, err)
			svc.Spec = tc.svc
			_, err = w.hub.CoreV1().Services("karmada-system").Update(context.Background(), svc, metav1.UpdateOptions{})
			require.NoError(t, err)
			w.sync()
			require.Equal(t, tc.want, string(w.hubSecret("karmada-system", "karmada-join-m1").Data["server"]))
		})
	}
}

func vap(name string) map[string]interface{} {
	return map[string]interface{}{
		"apiVersion": "admissionregistration.k8s.io/v1", "kind": "ValidatingAdmissionPolicy",
		"metadata": map[string]interface{}{"name": name},
		"spec":     map[string]interface{}{"failurePolicy": "Fail"},
	}
}

func guardrails(objs ...map[string]interface{}) *corev1.ConfigMap {
	b, _ := json.Marshal(objs)
	return &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: GuardrailsConfigMap, Namespace: "karmada-system"}, Data: map[string]string{"objects.json": string(b)}}
}

func TestRegistrarAppliesTheGuardrailsFirst(t *testing.T) {
	ctx := context.Background()
	vapGVR := guardrailKinds["admissionregistration.k8s.io/v1/ValidatingAdmissionPolicy"]
	w := newWorld(t, grant("m1", nil), joinSecret("m1"))
	w.sync()
	l, err := w.dyn.Resource(vapGVR).List(ctx, metav1.ListOptions{})
	require.NoError(t, err)
	require.Len(t, l.Items, 2)
	require.Equal(t, managedBy, l.Items[0].GetLabels()[ManagedLabel])

	t.Run("removes one the addon no longer renders", func(t *testing.T) {
		_, err := w.hub.CoreV1().ConfigMaps("karmada-system").Update(ctx, guardrails(vap("karmada-pull-only")), metav1.UpdateOptions{})
		require.NoError(t, err)
		w.sync()
		l, err := w.dyn.Resource(vapGVR).List(ctx, metav1.ListOptions{})
		require.NoError(t, err)
		require.Len(t, l.Items, 1)
		require.Equal(t, "karmada-pull-only", l.Items[0].GetName())
	})

	t.Run("issues no join token without them", func(t *testing.T) {
		w := newWorld(t, grant("m1", nil), joinSecret("m1"))
		require.NoError(t, w.hub.CoreV1().ConfigMaps("karmada-system").Delete(ctx, GuardrailsConfigMap, metav1.DeleteOptions{}))
		w.sync()
		require.Empty(t, w.joinTokens())
		require.Equal(t, "Degraded", w.hubConfigMap("karmada-registrar").Data["state"])
	})

	t.Run("refuses a kind it doesn't apply", func(t *testing.T) {
		w := newWorld(t, grant("m1", nil), joinSecret("m1"))
		_, err := w.hub.CoreV1().ConfigMaps("karmada-system").Update(ctx, guardrails(map[string]interface{}{
			"apiVersion": "v1", "kind": "Secret", "metadata": map[string]interface{}{"name": "x"},
		}), metav1.UpdateOptions{})
		require.NoError(t, err)
		w.sync()
		require.Empty(t, w.joinTokens())
		require.Contains(t, w.hubConfigMap("karmada-registrar").Data["message"], "no kind the registrar applies")
	})
}

// The control plane's Clusters are served by Karmada's aggregated API server, which runs no admission, so the
// registrar holds them to the rules instead.
func TestRegistrarRemovesClustersPushedIn(t *testing.T) {
	w := newWorld(t, grant("m1", nil, "team-a"), joinSecret("m1"), grant("m2", nil), joinSecret("m2"))
	ctx := context.Background()
	cluster := func(name, mode string, spec map[string]interface{}) {
		s := map[string]interface{}{"syncMode": mode}
		for k, v := range spec {
			s[k] = v
		}
		_, err := w.dyn.Resource(clustersGVR).Create(ctx, &unstructured.Unstructured{Object: map[string]interface{}{
			"apiVersion": "cluster.karmada.io/v1alpha1", "kind": "Cluster", "metadata": map[string]interface{}{"name": name}, "spec": s,
		}}, metav1.CreateOptions{})
		require.NoError(t, err)
	}
	cluster("m1", "Pull", nil)
	cluster("m2", "Push", map[string]interface{}{"apiEndpoint": "https://m2:6443", "impersonatorSecretRef": map[string]interface{}{"namespace": "karmada-cluster", "name": "m2"}})
	cluster("pushed", "Push", map[string]interface{}{"secretRef": map[string]interface{}{"namespace": "karmada-cluster", "name": "pushed"}})
	cluster("ungranted", "Pull", nil)
	w.sync()

	_, err := w.dyn.Resource(clustersGVR).Get(ctx, "m1", metav1.GetOptions{})
	require.NoError(t, err, "a granted member in Pull mode stays")
	// A granted member switched to push mode goes back to pull: deleting it would wait for ever on its Works, which
	// only its agent can remove.
	m2, err := w.dyn.Resource(clustersGVR).Get(ctx, "m2", metav1.GetOptions{})
	require.NoError(t, err)
	mode, _, _ := unstructured.NestedString(m2.Object, "spec", "syncMode")
	require.Equal(t, "Pull", mode)
	for _, gone := range []string{"pushed", "ungranted"} {
		_, err := w.dyn.Resource(clustersGVR).Get(ctx, gone, metav1.GetOptions{})
		require.True(t, apierrors.IsNotFound(err), "Cluster %s should be gone", gone)
	}
	_, hasRef, _ := unstructured.NestedMap(m2.Object, "spec", "impersonatorSecretRef")
	require.False(t, hasRef)
	require.Contains(t, w.out.String(), "put Cluster m2 back in Pull mode: it was in Push mode")
	require.Contains(t, w.out.String(), "removed Cluster ungranted: no member-grant names it")
}
