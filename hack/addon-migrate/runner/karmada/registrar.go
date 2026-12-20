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
	"context"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"math/big"
	"sort"
	"strings"
	"time"

	authv1 "k8s.io/api/authentication/v1"
	certv1 "k8s.io/api/certificates/v1"
	corev1 "k8s.io/api/core/v1"
	rbacv1 "k8s.io/api/rbac/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/apimachinery/pkg/types"
	"k8s.io/client-go/dynamic"
	"k8s.io/client-go/kubernetes"
	"k8s.io/client-go/tools/clientcmd"
)

const (
	// GrantLabel marks the hub ConfigMaps the member-grant component writes, one per member.
	GrantLabel = "karmada.oam.dev/member-grant"
	// MemberLabel names the member an object the registrar writes in the control plane belongs to.
	MemberLabel = "karmada.oam.dev/member"
	// ManagedLabel marks what the registrar writes in the control plane, so it removes only its own.
	ManagedLabel = "karmada.oam.dev/managed-by"
	managedBy    = "karmada-addon-registrar"
	// StateAnnotation, MessageAnnotation and NotAfterAnnotation are what the registrar reports on a grant.
	StateAnnotation    = "karmada.oam.dev/state"
	MessageAnnotation  = "karmada.oam.dev/message"
	NotAfterAnnotation = "karmada.oam.dev/agent-certificate-not-after"
	// PlacementConfigMap is the ConfigMap in each granted namespace of the control plane that names the members the
	// namespace may place onto, as the placement policy reads it.
	PlacementConfigMap = "karmada-placement"
	// JoinTTL is how long a join token lasts.
	JoinTTL = time.Hour
)

var (
	clustersGVR = schema.GroupVersionResource{Group: "cluster.karmada.io", Version: "v1alpha1", Resource: "clusters"}
	crdGVR      = schema.GroupVersionResource{Group: "apiextensions.k8s.io", Version: "v1", Resource: "customresourcedefinitions"}
)

// ApplicationCRD is KubeVela's Application CRD, copied from the hub into the control plane so Karmada can propagate
// Applications to members that run KubeVela.
const ApplicationCRD = "applications.core.oam.dev"

// Karmada is a connection to a control plane as its admin.
type Karmada struct {
	Kube    kubernetes.Interface
	Dynamic dynamic.Interface
	Server  string
	CA      []byte
	// NotAfter is the soonest expiry of the CA, the admin certificate and the API server's serving certificate.
	NotAfter time.Time
}

// Registrar joins the members its grants name to one Karmada control plane, in pull mode, and registers the control
// plane with KubeVela. Its only credential for the control plane is the operator's admin kubeconfig, read on each pass
// and held in memory.
type Registrar struct {
	Hub          kubernetes.Interface
	HubDynamic   dynamic.Interface
	Namespace    string
	ControlPlane string
	Cluster      string
	// MemberHost is the name or address members reach the control plane at, from its Service's type: the in-cluster
	// name for ClusterIP, this host and the node port for NodePort, this host and 5443 for LoadBalancer.
	MemberHost   string
	KubeVelaTTL  time.Duration
	AgentTTL     time.Duration
	Applications bool
	Connect      func(ctx context.Context, kubeconfig []byte) (*Karmada, error)
	memberServer string
	// registered is the KubeVela cluster the last pass kept the token of, if any.
	registered string
	Now        func() time.Time
	Out        io.Writer
}

// Grant is one member-grant: the member's name, its labels and taints in the control plane, and the namespaces that
// may place onto it.
type Grant struct {
	Name       string
	ConfigMap  string
	Labels     map[string]string
	Taints     []corev1.Taint
	Namespaces []string
	NotAfter   time.Time
	// Pending is an approved CSR the signer has yet to issue, which needs no new token.
	Pending bool
}

// ResourceName is how the operator names a control plane's objects: the name, then karmada unless it holds it.
func ResourceName(controlPlane, suffix string) string {
	if strings.Contains(controlPlane, "karmada") {
		return controlPlane + "-" + suffix
	}
	return controlPlane + "-karmada-" + suffix
}

func (r *Registrar) logf(format string, a ...interface{}) {
	fmt.Fprintf(r.Out, "%s %s\n", r.Now().UTC().Format(time.RFC3339), fmt.Sprintf(format, a...))
}

// Sync is one pass. It returns an error only for what the next pass may fix by itself.
func (r *Registrar) Sync(ctx context.Context) error {
	admin, err := r.Hub.CoreV1().Secrets(r.Namespace).Get(ctx, ResourceName(r.ControlPlane, "admin-config"), metav1.GetOptions{})
	if err != nil {
		r.status(ctx, "Waiting", fmt.Sprintf("waiting for the operator to write %s: %v", ResourceName(r.ControlPlane, "admin-config"), err), nil, time.Time{})
		return nil
	}
	k, err := r.Connect(ctx, admin.Data["karmada.config"])
	if err != nil {
		r.status(ctx, "Waiting", fmt.Sprintf("waiting for the control plane to answer: %v", err), nil, time.Time{})
		return nil
	}

	var problems []string
	if err := r.findMemberServer(ctx); err != nil {
		problems = append(problems, err.Error())
	}
	registered := ""
	if err := r.registerWithKubeVela(ctx, k); err != nil {
		problems = append(problems, err.Error())
	} else {
		registered = r.Cluster
	}
	// No member joins until the guardrails are in the control plane.
	if err := r.applyGuardrails(ctx, k); err != nil {
		r.status(ctx, "Degraded", err.Error(), nil, k.NotAfter)
		return nil
	}
	grants, err := r.grants(ctx)
	if err != nil {
		return err
	}
	tokens, err := r.tokens(ctx, k)
	if err != nil {
		return err
	}
	granted := map[string]bool{}
	for _, g := range grants {
		granted[g.Name] = true
	}
	if err := r.review(ctx, k, grants, granted, tokens); err != nil {
		problems = append(problems, err.Error())
	}
	for _, g := range grants {
		if err := r.member(ctx, k, g, tokens); err != nil {
			problems = append(problems, fmt.Sprintf("%s: %v", g.Name, err))
		}
	}
	if err := r.placement(ctx, k, grants); err != nil {
		problems = append(problems, err.Error())
	}
	if err := r.forget(ctx, k, granted); err != nil {
		problems = append(problems, err.Error())
	}
	if r.Applications {
		if err := r.copyApplicationCRD(ctx, k); err != nil {
			problems = append(problems, err.Error())
		}
	}
	state, msg := "Ready", fmt.Sprintf("%d members granted", len(grants))
	if len(problems) > 0 {
		state, msg = "Degraded", problems[0]
	}
	r.registered = registered
	r.status(ctx, state, msg, grants, k.NotAfter)
	return nil
}

// findMemberServer works out the control plane's address as members reach it, from its Service.
func (r *Registrar) findMemberServer(ctx context.Context) error {
	name := ResourceName(r.ControlPlane, "apiserver")
	svc, err := r.Hub.CoreV1().Services(r.Namespace).Get(ctx, name, metav1.GetOptions{})
	if err != nil {
		return fmt.Errorf("can't read the control plane's Service %s: %v", name, err)
	}
	switch svc.Spec.Type {
	case corev1.ServiceTypeNodePort:
		for _, p := range svc.Spec.Ports {
			if p.NodePort != 0 {
				r.memberServer = fmt.Sprintf("https://%s:%d", r.MemberHost, p.NodePort)
			}
		}
	case corev1.ServiceTypeLoadBalancer:
		r.memberServer = fmt.Sprintf("https://%s:5443", r.MemberHost)
	default:
		r.memberServer = fmt.Sprintf("https://%s.%s.svc.cluster.local:5443", name, r.Namespace)
	}
	return nil
}

// registerWithKubeVela keeps the KubeVela cluster Secret's token fresh: a ServiceAccount bound to cluster-admin in the
// control plane, and a token for it that lasts KubeVelaTTL, the next minted when four fifths of it have passed.
func (r *Registrar) registerWithKubeVela(ctx context.Context, k *Karmada) error {
	sa := &corev1.ServiceAccount{ObjectMeta: metav1.ObjectMeta{Name: "kubevela", Namespace: "kube-system", Labels: map[string]string{ManagedLabel: managedBy}}}
	if _, err := k.Kube.CoreV1().ServiceAccounts("kube-system").Create(ctx, sa, metav1.CreateOptions{}); err != nil && !apierrors.IsAlreadyExists(err) {
		return fmt.Errorf("can't make the kubevela ServiceAccount in the control plane: %w", err)
	}
	crb := &rbacv1.ClusterRoleBinding{
		ObjectMeta: metav1.ObjectMeta{Name: "kubevela", Labels: map[string]string{ManagedLabel: managedBy}},
		RoleRef:    rbacv1.RoleRef{APIGroup: "rbac.authorization.k8s.io", Kind: "ClusterRole", Name: "cluster-admin"},
		Subjects:   []rbacv1.Subject{{Kind: "ServiceAccount", Name: "kubevela", Namespace: "kube-system"}},
	}
	if err := ensureClusterRoleBinding(ctx, k.Kube, crb); err != nil {
		return err
	}

	sec, err := r.Hub.CoreV1().Secrets("vela-system").Get(ctx, r.Cluster, metav1.GetOptions{})
	if err != nil {
		return fmt.Errorf("waiting for KubeVela's cluster Secret vela-system/%s: %v", r.Cluster, err)
	}
	due := r.Now().Add(-time.Second).Unix()
	fmt.Sscan(sec.Annotations["karmada.oam.dev/refresh-after"], &due)
	if len(sec.Data["token"]) > 0 && r.Now().Unix() < due {
		return nil
	}
	secs := int64(r.KubeVelaTTL / time.Second)
	tr, err := k.Kube.CoreV1().ServiceAccounts("kube-system").CreateToken(ctx, "kubevela", &authv1.TokenRequest{Spec: authv1.TokenRequestSpec{ExpirationSeconds: &secs}}, metav1.CreateOptions{})
	if err != nil {
		return fmt.Errorf("can't mint a token for kube-system/kubevela in the control plane: %w", err)
	}
	endpoint := fmt.Sprintf("https://%s.%s.svc.cluster.local:5443", ResourceName(r.ControlPlane, "apiserver"), r.Namespace)
	patch := map[string]interface{}{
		"metadata": map[string]interface{}{
			"labels": map[string]string{"cluster.core.oam.dev/cluster-credential-type": "ServiceAccountToken"},
			"annotations": map[string]string{
				"karmada.oam.dev/registered-at": r.Now().UTC().Format(time.RFC3339),
				"karmada.oam.dev/refresh-after": fmt.Sprint(r.Now().Add(r.KubeVelaTTL * 4 / 5).Unix()),
			},
		},
		"data": map[string][]byte{"endpoint": []byte(endpoint), "ca.crt": k.CA, "token": []byte(tr.Status.Token)},
	}
	b, _ := json.Marshal(patch)
	if _, err := r.Hub.CoreV1().Secrets("vela-system").Patch(ctx, r.Cluster, types.MergePatchType, b, metav1.PatchOptions{}); err != nil {
		return fmt.Errorf("can't write vela-system/%s: %w", r.Cluster, err)
	}
	r.logf("registered the control plane with KubeVela as %s, with a token for %s", r.Cluster, r.KubeVelaTTL)
	return nil
}

func (r *Registrar) grants(ctx context.Context) ([]Grant, error) {
	list, err := r.Hub.CoreV1().ConfigMaps(r.Namespace).List(ctx, metav1.ListOptions{LabelSelector: GrantLabel + "=true"})
	if err != nil {
		return nil, fmt.Errorf("can't list the member grants in %s: %w", r.Namespace, err)
	}
	var out []Grant
	for _, cm := range list.Items {
		g := Grant{Name: cm.Data["name"], ConfigMap: cm.Name}
		if g.Name == "" {
			continue
		}
		_ = json.Unmarshal([]byte(cm.Data["labels"]), &g.Labels)
		_ = json.Unmarshal([]byte(cm.Data["taints"]), &g.Taints)
		_ = json.Unmarshal([]byte(cm.Data["namespaces"]), &g.Namespaces)
		if t, err := time.Parse(time.RFC3339, cm.Annotations[NotAfterAnnotation]); err == nil {
			g.NotAfter = t
		}
		out = append(out, g)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out, nil
}

// tokens are the live join tokens in the control plane, by token ID, to the member each was issued for.
func (r *Registrar) tokens(ctx context.Context, k *Karmada) (map[string]string, error) {
	list, err := k.Kube.CoreV1().Secrets("kube-system").List(ctx, metav1.ListOptions{LabelSelector: ManagedLabel + "=" + managedBy})
	if err != nil {
		return nil, fmt.Errorf("can't list the join tokens: %w", err)
	}
	out := map[string]string{}
	for _, s := range list.Items {
		if s.Type != "bootstrap.kubernetes.io/token" {
			continue
		}
		exp, err := time.Parse(time.RFC3339, string(s.Data["expiration"]))
		if err != nil || !r.Now().Before(exp) {
			continue
		}
		out[string(s.Data["token-id"])] = s.Labels[MemberLabel]
	}
	return out, nil
}

// review decides every CSR waiting in the control plane, and notes when each granted member's newest certificate
// runs out.
func (r *Registrar) review(ctx context.Context, k *Karmada, grants []Grant, granted map[string]bool, tokens map[string]string) error {
	list, err := k.Kube.CertificatesV1().CertificateSigningRequests().List(ctx, metav1.ListOptions{})
	if err != nil {
		return fmt.Errorf("can't list the CSRs: %w", err)
	}
	for i := range list.Items {
		csr := &list.Items[i]
		v := Decide(csr, granted, tokens, r.AgentTTL)
		switch {
		case v.Approve:
			csr.Status.Conditions = append(csr.Status.Conditions, certv1.CertificateSigningRequestCondition{
				Type: certv1.CertificateApproved, Status: corev1.ConditionTrue, Reason: "KarmadaAddonRegistrar", Message: v.Reason,
			})
			if _, err := k.Kube.CertificatesV1().CertificateSigningRequests().UpdateApproval(ctx, csr.Name, csr, metav1.UpdateOptions{}); err != nil {
				return fmt.Errorf("can't approve %s: %w", csr.Name, err)
			}
			r.logf("approved %s for %s", csr.Name, v.Member)
		case v.Deny:
			csr.Status.Conditions = append(csr.Status.Conditions, certv1.CertificateSigningRequestCondition{
				Type: certv1.CertificateDenied, Status: corev1.ConditionTrue, Reason: "KarmadaAddonRegistrar", Message: v.Reason,
			})
			if _, err := k.Kube.CertificatesV1().CertificateSigningRequests().UpdateApproval(ctx, csr.Name, csr, metav1.UpdateOptions{}); err != nil {
				return fmt.Errorf("can't deny %s: %w", csr.Name, err)
			}
			r.logf("denied %s: %s", csr.Name, v.Reason)
		}
	}
	// A join token has done its work once its agent has registered: the register step reads its certificate back
	// with the token, so it stays until then. Its CSR's name, which the token's id is part of, can't be asked for twice.
	for i := range list.Items {
		csr := &list.Items[i]
		id := strings.TrimPrefix(csr.Spec.Username, BootstrapUserPrefix)
		member, live := tokens[id]
		if id == csr.Spec.Username || !live || len(csr.Status.Certificate) == 0 {
			continue
		}
		if _, err := k.Dynamic.Resource(clustersGVR).Get(ctx, member, metav1.GetOptions{}); err == nil {
			r.dropToken(ctx, k, id, member)
		}
	}
	// Issued certificates tell when each member next needs a join token.
	for i := range grants {
		g := &grants[i]
		for _, csr := range list.Items {
			if !issuedFor(&csr, g.Name) {
				continue
			}
			if len(csr.Status.Certificate) == 0 {
				g.Pending = true
				continue
			}
			if t, ok := notAfter(csr.Status.Certificate); ok && t.After(g.NotAfter) {
				g.NotAfter = t
			}
		}
	}
	return nil
}

// issuedFor is whether a CSR is one the registrar approved for member.
func issuedFor(csr *certv1.CertificateSigningRequest, member string) bool {
	for _, c := range csr.Status.Conditions {
		if c.Type == certv1.CertificateApproved && c.Reason == "KarmadaAddonRegistrar" {
			return csr.Spec.Username == AgentUserPrefix+member || contains(csr.Spec.Groups, BootstrapGroupPrefix+member)
		}
	}
	return false
}

func notAfter(pemData []byte) (time.Time, bool) {
	block, _ := pem.Decode(pemData)
	if block == nil {
		return time.Time{}, false
	}
	c, err := x509.ParseCertificate(block.Bytes)
	if err != nil {
		return time.Time{}, false
	}
	return c.NotAfter, true
}

func (r *Registrar) dropToken(ctx context.Context, k *Karmada, id, member string) {
	if err := k.Kube.CoreV1().Secrets("kube-system").Delete(ctx, "bootstrap-token-"+id, metav1.DeleteOptions{}); err != nil && !apierrors.IsNotFound(err) {
		r.logf("can't delete the join token for %s: %v", member, err)
	}
	if err := r.writeJoin(ctx, member, nil); err != nil {
		r.logf("can't clear karmada-join-%s: %v", member, err)
	}
}

// member keeps one granted member's access in the control plane: its agent's RBAC as upstream's karmadactl register
// writes it, its Cluster's labels and taints, and a join token while it holds no live certificate.
func (r *Registrar) member(ctx context.Context, k *Karmada, g Grant, tokens map[string]string) error {
	if err := r.agentRBAC(ctx, k, g.Name); err != nil {
		return err
	}
	if err := r.clusterMeta(ctx, k, g); err != nil {
		return err
	}
	state, msg := "Joined", fmt.Sprintf("the agent's certificate runs to %s", g.NotAfter.UTC().Format(time.RFC3339))
	if g.Pending {
		state, msg = "Joining", "the member's certificate is approved and waits for the signer"
	} else if !r.Now().Before(g.NotAfter) {
		live := ""
		for id, m := range tokens {
			if m == g.Name {
				live = id
			}
		}
		if live == "" {
			id, err := r.issueToken(ctx, k, g.Name)
			if err != nil {
				return err
			}
			live = id
			r.logf("issued a join token for %s, for %s", g.Name, JoinTTL)
		}
		state, msg = "WaitingForMember", fmt.Sprintf("join token %s is in %s/karmada-join-%s for an hour: copy it to the member as its join Secret", live, r.Namespace, g.Name)
	}
	ann := map[string]interface{}{StateAnnotation: state, MessageAnnotation: msg}
	if !g.NotAfter.IsZero() {
		ann[NotAfterAnnotation] = g.NotAfter.UTC().Format(time.RFC3339)
	}
	b, _ := json.Marshal(map[string]interface{}{"metadata": map[string]interface{}{"annotations": ann}})
	if _, err := r.Hub.CoreV1().ConfigMaps(r.Namespace).Patch(ctx, g.ConfigMap, types.MergePatchType, b, metav1.PatchOptions{}); err != nil {
		return fmt.Errorf("can't report on %s: %w", g.ConfigMap, err)
	}
	return nil
}

// agentRBAC is upstream's register RBAC for one member, made with the admin credential rather than through a
// bootstrap token's rbac-generator certificate: the agent's own Cluster and its status, Works in karmada-es-<member>,
// leases, events and CSRs; and for the join token's group, creating its CSR and reading it back by name.
func (r *Registrar) agentRBAC(ctx context.Context, k *Karmada, member string) error {
	labels := map[string]string{ManagedLabel: managedBy, MemberLabel: member}
	user := AgentUserPrefix + member
	cr := &rbacv1.ClusterRole{
		ObjectMeta: metav1.ObjectMeta{Name: fmt.Sprintf("system:karmada:%s:agent", member), Labels: labels},
		Rules: []rbacv1.PolicyRule{
			{APIGroups: []string{"cluster.karmada.io"}, Resources: []string{"clusters"}, ResourceNames: []string{member}, Verbs: []string{"get", "delete"}},
			{APIGroups: []string{"cluster.karmada.io"}, Resources: []string{"clusters"}, Verbs: []string{"create", "list", "watch"}},
			{APIGroups: []string{"cluster.karmada.io"}, Resources: []string{"clusters/status"}, ResourceNames: []string{member}, Verbs: []string{"update"}},
			{APIGroups: []string{"config.karmada.io"}, Resources: []string{"resourceinterpreterwebhookconfigurations", "resourceinterpretercustomizations"}, Verbs: []string{"get", "list", "watch"}},
			{APIGroups: []string{""}, Resources: []string{"namespaces"}, Verbs: []string{"get"}},
			{APIGroups: []string{"coordination.k8s.io"}, Resources: []string{"leases"}, Verbs: []string{"get", "create", "update"}},
			{APIGroups: []string{"certificates.k8s.io"}, Resources: []string{"certificatesigningrequests"}, Verbs: []string{"get", "create"}},
			{APIGroups: []string{""}, Resources: []string{"services"}, Verbs: []string{"list", "watch"}},
			{APIGroups: []string{""}, Resources: []string{"events"}, Verbs: []string{"patch", "create", "update"}},
		},
	}
	if err := ensureClusterRole(ctx, k.Kube, cr); err != nil {
		return err
	}
	if err := ensureClusterRoleBinding(ctx, k.Kube, &rbacv1.ClusterRoleBinding{
		ObjectMeta: metav1.ObjectMeta{Name: cr.Name, Labels: labels},
		RoleRef:    rbacv1.RoleRef{APIGroup: "rbac.authorization.k8s.io", Kind: "ClusterRole", Name: cr.Name},
		Subjects:   []rbacv1.Subject{{APIGroup: "rbac.authorization.k8s.io", Kind: "User", Name: user}},
	}); err != nil {
		return err
	}
	// The agent checks karmada-cluster is there, and may only read namespaces.
	if _, err := k.Kube.CoreV1().Namespaces().Create(ctx, &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: "karmada-cluster"}}, metav1.CreateOptions{}); err != nil && !apierrors.IsAlreadyExists(err) {
		return fmt.Errorf("can't make karmada-cluster: %w", err)
	}
	es := "karmada-es-" + member
	if _, err := k.Kube.CoreV1().Namespaces().Create(ctx, &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: es}}, metav1.CreateOptions{}); err != nil && !apierrors.IsAlreadyExists(err) {
		return fmt.Errorf("can't make %s: %w", es, err)
	}
	work := &rbacv1.Role{
		ObjectMeta: metav1.ObjectMeta{Name: fmt.Sprintf("system:karmada:%s:agent-work", member), Namespace: es, Labels: labels},
		Rules: []rbacv1.PolicyRule{
			{APIGroups: []string{"work.karmada.io"}, Resources: []string{"works"}, Verbs: []string{"get", "create", "list", "watch", "update", "delete"}},
			{APIGroups: []string{"work.karmada.io"}, Resources: []string{"works/status"}, Verbs: []string{"patch", "update"}},
		},
	}
	if err := ensureRole(ctx, k.Kube, work); err != nil {
		return err
	}
	if err := ensureRoleBinding(ctx, k.Kube, &rbacv1.RoleBinding{
		ObjectMeta: metav1.ObjectMeta{Name: work.Name, Namespace: es, Labels: labels},
		RoleRef:    rbacv1.RoleRef{APIGroup: "rbac.authorization.k8s.io", Kind: "Role", Name: work.Name},
		Subjects:   []rbacv1.Subject{{APIGroup: "rbac.authorization.k8s.io", Kind: "User", Name: user}},
	}); err != nil {
		return err
	}
	join := &rbacv1.ClusterRole{
		ObjectMeta: metav1.ObjectMeta{Name: "karmada:join:" + member, Labels: labels},
		Rules: []rbacv1.PolicyRule{
			{APIGroups: []string{"certificates.k8s.io"}, Resources: []string{"certificatesigningrequests"}, Verbs: []string{"create", "get"}},
		},
	}
	if err := ensureClusterRole(ctx, k.Kube, join); err != nil {
		return err
	}
	return ensureClusterRoleBinding(ctx, k.Kube, &rbacv1.ClusterRoleBinding{
		ObjectMeta: metav1.ObjectMeta{Name: join.Name, Labels: labels},
		RoleRef:    rbacv1.RoleRef{APIGroup: "rbac.authorization.k8s.io", Kind: "ClusterRole", Name: join.Name},
		Subjects:   []rbacv1.Subject{{APIGroup: "rbac.authorization.k8s.io", Kind: "Group", Name: BootstrapGroupPrefix + member}},
	})
}

// clusterMeta sets the grant's labels and taints on the member's Cluster once its agent has made it, keeping the
// taints Karmada's own controllers set.
func (r *Registrar) clusterMeta(ctx context.Context, k *Karmada, g Grant) error {
	c, err := k.Dynamic.Resource(clustersGVR).Get(ctx, g.Name, metav1.GetOptions{})
	if apierrors.IsNotFound(err) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("can't read the Cluster: %w", err)
	}
	want := c.DeepCopy()
	labels := want.GetLabels()
	if labels == nil {
		labels = map[string]string{}
	}
	ann := want.GetAnnotations()
	if ann == nil {
		ann = map[string]string{}
	}
	for _, key := range strings.Split(ann["karmada.oam.dev/grant-labels"], ",") {
		if key != "" {
			if _, keep := g.Labels[key]; !keep {
				delete(labels, key)
			}
		}
	}
	var keys []string
	for key, v := range g.Labels {
		labels[key] = v
		keys = append(keys, key)
	}
	sort.Strings(keys)
	labels[ManagedLabel] = managedBy
	ann["karmada.oam.dev/grant-labels"] = strings.Join(keys, ",")
	want.SetLabels(labels)
	want.SetAnnotations(ann)
	var taints []interface{}
	old, _, _ := unstructured.NestedSlice(want.Object, "spec", "taints")
	for _, t := range old {
		if m, ok := t.(map[string]interface{}); ok {
			if key, _ := m["key"].(string); strings.HasPrefix(key, "cluster.karmada.io/") {
				taints = append(taints, m)
			}
		}
	}
	for _, t := range g.Taints {
		m := map[string]interface{}{"key": t.Key, "effect": string(t.Effect)}
		if t.Value != "" {
			m["value"] = t.Value
		}
		taints = append(taints, m)
	}
	if len(taints) > 0 {
		_ = unstructured.SetNestedSlice(want.Object, taints, "spec", "taints")
	} else {
		unstructured.RemoveNestedField(want.Object, "spec", "taints")
	}
	if equalJSON(c.Object, want.Object) {
		return nil
	}
	if _, err := k.Dynamic.Resource(clustersGVR).Update(ctx, want, metav1.UpdateOptions{}); err != nil {
		return fmt.Errorf("can't set the Cluster's labels and taints: %w", err)
	}
	return nil
}

func equalJSON(a, b interface{}) bool {
	x, _ := json.Marshal(a)
	y, _ := json.Marshal(b)
	return string(x) == string(y)
}

// issueToken makes a one-hour bootstrap token for member, good only to authenticate, in that member's group, and
// writes it with the CA and the control plane's address into the hub's karmada-join-<member>.
func (r *Registrar) issueToken(ctx context.Context, k *Karmada, member string) (string, error) {
	id, secret := randomString(6), randomString(16)
	tok := &corev1.Secret{
		ObjectMeta: metav1.ObjectMeta{
			Name: "bootstrap-token-" + id, Namespace: "kube-system",
			Labels: map[string]string{ManagedLabel: managedBy, MemberLabel: member},
		},
		Type: "bootstrap.kubernetes.io/token",
		Data: map[string][]byte{
			"token-id":                       []byte(id),
			"token-secret":                   []byte(secret),
			"expiration":                     []byte(r.Now().Add(JoinTTL).UTC().Format(time.RFC3339)),
			"usage-bootstrap-authentication": []byte("true"),
			"auth-extra-groups":              []byte(BootstrapGroupPrefix + member),
			"description":                    []byte("join token for Karmada member " + member + ", issued by the karmada addon"),
		},
	}
	if _, err := k.Kube.CoreV1().Secrets("kube-system").Create(ctx, tok, metav1.CreateOptions{}); err != nil {
		return "", fmt.Errorf("can't make a join token: %w", err)
	}
	if err := r.writeJoin(ctx, member, map[string][]byte{
		"token":           []byte(id + "." + secret),
		"ca.crt":          k.CA,
		"server":          []byte(r.memberServer),
		"certificate-ttl": []byte(r.AgentTTL.String()),
		"expires-at":      []byte(r.Now().Add(JoinTTL).UTC().Format(time.RFC3339)),
	}); err != nil {
		return "", err
	}
	return id, nil
}

// writeJoin sets the hub's join Secret for member to data, or empties it.
func (r *Registrar) writeJoin(ctx context.Context, member string, data map[string][]byte) error {
	patch := map[string]interface{}{"data": map[string]interface{}{"token": nil, "ca.crt": nil, "server": nil, "certificate-ttl": nil, "expires-at": nil}}
	if data != nil {
		patch["data"] = data
	}
	b, _ := json.Marshal(patch)
	_, err := r.Hub.CoreV1().Secrets(r.Namespace).Patch(ctx, "karmada-join-"+member, types.MergePatchType, b, metav1.PatchOptions{})
	if err != nil {
		return fmt.Errorf("can't write %s/karmada-join-%s: %w", r.Namespace, member, err)
	}
	return nil
}

// placement writes, in each namespace of the control plane some grant names, the members that namespace may place
// onto, and removes it from namespaces no grant names any more.
func (r *Registrar) placement(ctx context.Context, k *Karmada, grants []Grant) error {
	by := map[string][]string{}
	for _, g := range grants {
		for _, ns := range g.Namespaces {
			by[ns] = append(by[ns], g.Name)
		}
	}
	for ns, members := range by {
		sort.Strings(members)
		if _, err := k.Kube.CoreV1().Namespaces().Create(ctx, &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: ns}}, metav1.CreateOptions{}); err != nil && !apierrors.IsAlreadyExists(err) {
			return fmt.Errorf("can't make namespace %s in the control plane: %w", ns, err)
		}
		cm := &corev1.ConfigMap{
			ObjectMeta: metav1.ObjectMeta{Name: PlacementConfigMap, Namespace: ns, Labels: map[string]string{ManagedLabel: managedBy}},
			Data:       map[string]string{"clusters": strings.Join(members, ",")},
		}
		cur, err := k.Kube.CoreV1().ConfigMaps(ns).Get(ctx, PlacementConfigMap, metav1.GetOptions{})
		switch {
		case apierrors.IsNotFound(err):
			_, err = k.Kube.CoreV1().ConfigMaps(ns).Create(ctx, cm, metav1.CreateOptions{})
		case err == nil && cur.Data["clusters"] != cm.Data["clusters"]:
			cur.Data = cm.Data
			_, err = k.Kube.CoreV1().ConfigMaps(ns).Update(ctx, cur, metav1.UpdateOptions{})
		}
		if err != nil {
			return fmt.Errorf("can't write %s/%s: %w", ns, PlacementConfigMap, err)
		}
	}
	list, err := k.Kube.CoreV1().ConfigMaps("").List(ctx, metav1.ListOptions{LabelSelector: ManagedLabel + "=" + managedBy})
	if err != nil {
		return fmt.Errorf("can't list the placement ConfigMaps: %w", err)
	}
	for _, cm := range list.Items {
		if cm.Name == PlacementConfigMap && by[cm.Namespace] == nil {
			if err := k.Kube.CoreV1().ConfigMaps(cm.Namespace).Delete(ctx, cm.Name, metav1.DeleteOptions{}); err != nil && !apierrors.IsNotFound(err) {
				return err
			}
		}
	}
	return nil
}

// forget removes what the registrar made for members no grant names any more: their Clusters, which takes Karmada's
// Works for them, their RBAC and their join tokens.
// clusterRefused says why a Cluster breaks the control plane's rules, and whether it is a granted member's, which is
// put back in pull mode rather than removed: removing it would wait for ever on Works only its agent can clear.
// "" when it keeps them.
func clusterRefused(c map[string]interface{}, granted map[string]bool) (why string, member bool) {
	name, _, _ := unstructured.NestedString(c, "metadata", "name")
	mode, _, _ := unstructured.NestedString(c, "spec", "syncMode")
	_, secret, _ := unstructured.NestedMap(c, "spec", "secretRef")
	_, impersonator, _ := unstructured.NestedMap(c, "spec", "impersonatorSecretRef")
	switch {
	case !granted[name]:
		return "no member-grant names it", false
	case mode != "Pull":
		return fmt.Sprintf("it was in %s mode, and this control plane takes members in Pull mode only", mode), true
	case secret || impersonator:
		return "it named a Secret of the member's, and this control plane keeps no member credential", true
	}
	return "", false
}

func (r *Registrar) forget(ctx context.Context, k *Karmada, granted map[string]bool) error {
	sel := metav1.ListOptions{LabelSelector: ManagedLabel + "=" + managedBy}
	gone := func(labels map[string]string) bool {
		m, ok := labels[MemberLabel]
		return ok && !granted[m]
	}
	// Karmada's aggregated API server serves Clusters with no admission, so no policy can refuse one: every Cluster
	// is held to the rules here, whoever made it.
	clusters, err := k.Dynamic.Resource(clustersGVR).List(ctx, metav1.ListOptions{})
	if err != nil {
		return fmt.Errorf("can't list the Clusters: %w", err)
	}
	for _, c := range clusters.Items {
		why, member := clusterRefused(c.Object, granted)
		switch {
		case why == "":
		case member:
			patch := []byte(`{"spec":{"syncMode":"Pull","secretRef":null,"impersonatorSecretRef":null}}`)
			if _, err := k.Dynamic.Resource(clustersGVR).Patch(ctx, c.GetName(), types.MergePatchType, patch, metav1.PatchOptions{}); err != nil {
				return err
			}
			r.logf("put Cluster %s back in Pull mode: %s", c.GetName(), why)
		default:
			if err := k.Dynamic.Resource(clustersGVR).Delete(ctx, c.GetName(), metav1.DeleteOptions{}); err != nil && !apierrors.IsNotFound(err) {
				return err
			}
			r.logf("removed Cluster %s: %s", c.GetName(), why)
		}
	}
	crbs, err := k.Kube.RbacV1().ClusterRoleBindings().List(ctx, sel)
	if err != nil {
		return err
	}
	for _, b := range crbs.Items {
		if gone(b.Labels) {
			_ = k.Kube.RbacV1().ClusterRoleBindings().Delete(ctx, b.Name, metav1.DeleteOptions{})
		}
	}
	crs, err := k.Kube.RbacV1().ClusterRoles().List(ctx, sel)
	if err != nil {
		return err
	}
	for _, c := range crs.Items {
		if gone(c.Labels) {
			_ = k.Kube.RbacV1().ClusterRoles().Delete(ctx, c.Name, metav1.DeleteOptions{})
		}
	}
	toks, err := k.Kube.CoreV1().Secrets("kube-system").List(ctx, sel)
	if err != nil {
		return err
	}
	for _, s := range toks.Items {
		if gone(s.Labels) {
			_ = k.Kube.CoreV1().Secrets("kube-system").Delete(ctx, s.Name, metav1.DeleteOptions{})
		}
	}
	return nil
}

// GuardrailsConfigMap holds, under objects.json, what the registrar keeps in the control plane: the admission policies
// that hold it to pull mode and to each namespace's granted members, and the resource interpreter for Applications.
const GuardrailsConfigMap = "karmada-guardrails"

// guardrailKinds are the kinds the guardrails may hold, and their resources.
var guardrailKinds = map[string]schema.GroupVersionResource{
	"admissionregistration.k8s.io/v1/ValidatingAdmissionPolicy":        {Group: "admissionregistration.k8s.io", Version: "v1", Resource: "validatingadmissionpolicies"},
	"admissionregistration.k8s.io/v1/ValidatingAdmissionPolicyBinding": {Group: "admissionregistration.k8s.io", Version: "v1", Resource: "validatingadmissionpolicybindings"},
	"config.karmada.io/v1alpha1/ResourceInterpreterCustomization":      {Group: "config.karmada.io", Version: "v1alpha1", Resource: "resourceinterpretercustomizations"},
}

// applyGuardrails puts the guardrails in the control plane as the addon renders them, and removes those it no longer
// renders.
func (r *Registrar) applyGuardrails(ctx context.Context, k *Karmada) error {
	cm, err := r.Hub.CoreV1().ConfigMaps(r.Namespace).Get(ctx, GuardrailsConfigMap, metav1.GetOptions{})
	if err != nil {
		return fmt.Errorf("can't read the guardrails %s/%s: %v", r.Namespace, GuardrailsConfigMap, err)
	}
	var objs []map[string]interface{}
	if err := json.Unmarshal([]byte(cm.Data["objects.json"]), &objs); err != nil || len(objs) == 0 {
		return fmt.Errorf("%s/%s holds no guardrails: %v", r.Namespace, GuardrailsConfigMap, err)
	}
	want := map[schema.GroupVersionResource]map[string]bool{}
	for _, o := range objs {
		u := &unstructured.Unstructured{Object: o}
		gvr, ok := guardrailKinds[u.GetAPIVersion()+"/"+u.GetKind()]
		if !ok {
			return fmt.Errorf("guardrail %s %s is no kind the registrar applies", u.GetKind(), u.GetName())
		}
		labels := u.GetLabels()
		if labels == nil {
			labels = map[string]string{}
		}
		labels[ManagedLabel] = managedBy
		u.SetLabels(labels)
		if err := applyObject(ctx, k.Dynamic.Resource(gvr), u); err != nil {
			return fmt.Errorf("can't apply guardrail %s %s: %w", u.GetKind(), u.GetName(), err)
		}
		if want[gvr] == nil {
			want[gvr] = map[string]bool{}
		}
		want[gvr][u.GetName()] = true
	}
	for _, gvr := range guardrailKinds {
		list, err := k.Dynamic.Resource(gvr).List(ctx, metav1.ListOptions{LabelSelector: ManagedLabel + "=" + managedBy})
		if err != nil {
			return fmt.Errorf("can't list the guardrails: %w", err)
		}
		for _, o := range list.Items {
			if !want[gvr][o.GetName()] {
				if err := k.Dynamic.Resource(gvr).Delete(ctx, o.GetName(), metav1.DeleteOptions{}); err != nil && !apierrors.IsNotFound(err) {
					return err
				}
			}
		}
	}
	return nil
}

// applyObject makes want, or sets its labels and every field but metadata and status on the one there.
func applyObject(ctx context.Context, c dynamic.ResourceInterface, want *unstructured.Unstructured) error {
	cur, err := c.Get(ctx, want.GetName(), metav1.GetOptions{})
	if apierrors.IsNotFound(err) {
		_, err = c.Create(ctx, want, metav1.CreateOptions{FieldManager: managedBy})
		return err
	}
	if err != nil {
		return err
	}
	next := cur.DeepCopy()
	for key, v := range want.Object {
		if key != "metadata" && key != "status" {
			next.Object[key] = v
		}
	}
	labels := next.GetLabels()
	if labels == nil {
		labels = map[string]string{}
	}
	for key, v := range want.GetLabels() {
		labels[key] = v
	}
	next.SetLabels(labels)
	if equalJSON(cur.Object, next.Object) {
		return nil
	}
	_, err = c.Update(ctx, next, metav1.UpdateOptions{FieldManager: managedBy})
	return err
}

// copyApplicationCRD puts the hub's Application CRD in the control plane, so Applications can be propagated.
func (r *Registrar) copyApplicationCRD(ctx context.Context, k *Karmada) error {
	src, err := r.HubDynamic.Resource(crdGVR).Get(ctx, ApplicationCRD, metav1.GetOptions{})
	if err != nil {
		return fmt.Errorf("can't read the hub's %s: %w", ApplicationCRD, err)
	}
	spec, _, _ := unstructured.NestedMap(src.Object, "spec")
	want := &unstructured.Unstructured{Object: map[string]interface{}{
		"apiVersion": "apiextensions.k8s.io/v1",
		"kind":       "CustomResourceDefinition",
		"metadata":   map[string]interface{}{"name": ApplicationCRD, "labels": map[string]interface{}{ManagedLabel: managedBy}},
		"spec":       spec,
	}}
	err = applyObject(ctx, k.Dynamic.Resource(crdGVR), want)
	if err != nil {
		return fmt.Errorf("can't put %s in the control plane: %w", ApplicationCRD, err)
	}
	return nil
}

// status reports on the registrar's ConfigMap, which the addon's verify step and the in-use guard read.
func (r *Registrar) status(ctx context.Context, state, msg string, grants []Grant, certs time.Time) {
	data := map[string]interface{}{"state": state, "message": msg, "updated": r.Now().UTC().Format(time.RFC3339), "members": fmt.Sprint(len(grants))}
	data["registeredAs"] = r.registered
	if !certs.IsZero() {
		data["certificatesNotAfter"] = certs.UTC().Format(time.RFC3339)
		data["certificatesDaysLeft"] = fmt.Sprint(int(certs.Sub(r.Now()).Hours() / 24))
	}
	b, _ := json.Marshal(map[string]interface{}{"data": data})
	if _, err := r.Hub.CoreV1().ConfigMaps(r.Namespace).Patch(ctx, "karmada-registrar", types.MergePatchType, b, metav1.PatchOptions{}); err != nil {
		r.logf("can't report on %s/karmada-registrar: %v", r.Namespace, err)
	}
	r.logf("%s: %s", state, msg)
}

func ensureClusterRole(ctx context.Context, c kubernetes.Interface, want *rbacv1.ClusterRole) error {
	cur, err := c.RbacV1().ClusterRoles().Get(ctx, want.Name, metav1.GetOptions{})
	if apierrors.IsNotFound(err) {
		_, err = c.RbacV1().ClusterRoles().Create(ctx, want, metav1.CreateOptions{})
		return err
	}
	if err != nil || equalJSON(cur.Rules, want.Rules) {
		return err
	}
	cur.Rules = want.Rules
	_, err = c.RbacV1().ClusterRoles().Update(ctx, cur, metav1.UpdateOptions{})
	return err
}

func ensureClusterRoleBinding(ctx context.Context, c kubernetes.Interface, want *rbacv1.ClusterRoleBinding) error {
	cur, err := c.RbacV1().ClusterRoleBindings().Get(ctx, want.Name, metav1.GetOptions{})
	if apierrors.IsNotFound(err) {
		_, err = c.RbacV1().ClusterRoleBindings().Create(ctx, want, metav1.CreateOptions{})
		return err
	}
	if err != nil || (equalJSON(cur.Subjects, want.Subjects) && cur.RoleRef == want.RoleRef) {
		return err
	}
	if cur.RoleRef != want.RoleRef {
		if err := c.RbacV1().ClusterRoleBindings().Delete(ctx, want.Name, metav1.DeleteOptions{}); err != nil {
			return err
		}
		_, err = c.RbacV1().ClusterRoleBindings().Create(ctx, want, metav1.CreateOptions{})
		return err
	}
	cur.Subjects = want.Subjects
	_, err = c.RbacV1().ClusterRoleBindings().Update(ctx, cur, metav1.UpdateOptions{})
	return err
}

func ensureRole(ctx context.Context, c kubernetes.Interface, want *rbacv1.Role) error {
	cur, err := c.RbacV1().Roles(want.Namespace).Get(ctx, want.Name, metav1.GetOptions{})
	if apierrors.IsNotFound(err) {
		_, err = c.RbacV1().Roles(want.Namespace).Create(ctx, want, metav1.CreateOptions{})
		return err
	}
	if err != nil || equalJSON(cur.Rules, want.Rules) {
		return err
	}
	cur.Rules = want.Rules
	_, err = c.RbacV1().Roles(want.Namespace).Update(ctx, cur, metav1.UpdateOptions{})
	return err
}

func ensureRoleBinding(ctx context.Context, c kubernetes.Interface, want *rbacv1.RoleBinding) error {
	_, err := c.RbacV1().RoleBindings(want.Namespace).Get(ctx, want.Name, metav1.GetOptions{})
	if apierrors.IsNotFound(err) {
		_, err = c.RbacV1().RoleBindings(want.Namespace).Create(ctx, want, metav1.CreateOptions{})
	}
	return err
}

const tokenAlphabet = "abcdefghijklmnopqrstuvwxyz0123456789"

// randomString is n characters of a bootstrap token's alphabet, from crypto/rand.
func randomString(n int) string {
	b := make([]byte, n)
	max := big.NewInt(int64(len(tokenAlphabet)))
	for i := range b {
		v, err := rand.Int(rand.Reader, max)
		if err != nil {
			panic(err)
		}
		b[i] = tokenAlphabet[v.Int64()]
	}
	return string(b)
}

// Connect reads an admin kubeconfig into clients, and notes when its certificates and the API server's run out.
func Connect(ctx context.Context, kubeconfig []byte) (*Karmada, error) {
	cfg, err := clientcmd.RESTConfigFromKubeConfig(kubeconfig)
	if err != nil {
		return nil, err
	}
	kc, err := kubernetes.NewForConfig(cfg)
	if err != nil {
		return nil, err
	}
	dc, err := dynamic.NewForConfig(cfg)
	if err != nil {
		return nil, err
	}
	if _, err := kc.Discovery().ServerVersion(); err != nil {
		return nil, err
	}
	k := &Karmada{Kube: kc, Dynamic: dc, Server: cfg.Host, CA: cfg.CAData}
	for _, p := range [][]byte{cfg.CAData, cfg.CertData} {
		if t, ok := notAfter(p); ok && (k.NotAfter.IsZero() || t.Before(k.NotAfter)) {
			k.NotAfter = t
		}
	}
	pool := x509.NewCertPool()
	pool.AppendCertsFromPEM(cfg.CAData)
	host := strings.TrimPrefix(cfg.Host, "https://")
	d := &tls.Dialer{Config: &tls.Config{RootCAs: pool, MinVersion: tls.VersionTLS12}}
	if conn, err := d.DialContext(ctx, "tcp", host); err == nil {
		if peers := conn.(*tls.Conn).ConnectionState().PeerCertificates; len(peers) > 0 && peers[0].NotAfter.Before(k.NotAfter) {
			k.NotAfter = peers[0].NotAfter
		}
		conn.Close()
	}
	return k, nil
}
