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
	"crypto/x509"
	"encoding/pem"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	certv1 "k8s.io/api/certificates/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/client-go/kubernetes"
	"k8s.io/client-go/kubernetes/fake"
	k8stesting "k8s.io/client-go/testing"
	"k8s.io/client-go/tools/clientcmd"
)

type member struct {
	reg     *Register
	member  *fake.Clientset
	cp      *fake.Clientset
	created []*certv1.CertificateSigningRequest
	used    string
	now     time.Time
}

// newMember is a member with the join Secret's files given, whose control plane answers each CSR with answer.
func newMember(t *testing.T, files map[string]string, answer func(*certv1.CertificateSigningRequest)) *member {
	dir := t.TempDir()
	for k, v := range files {
		require.NoError(t, os.WriteFile(filepath.Join(dir, k), []byte(v), 0o600))
	}
	m := &member{now: time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)}
	m.member = fake.NewSimpleClientset(&corev1.Secret{ObjectMeta: metav1.ObjectMeta{Name: KubeconfigSecret, Namespace: "karmada-system"}})
	m.cp = fake.NewSimpleClientset()
	m.cp.PrependReactor("create", "certificatesigningrequests", func(a k8stesting.Action) (bool, runtime.Object, error) {
		csr := a.(k8stesting.CreateAction).GetObject().(*certv1.CertificateSigningRequest)
		m.created = append(m.created, csr.DeepCopy())
		answer(csr)
		return false, nil, nil
	})
	m.reg = &Register{
		Member: m.member, Namespace: "karmada-system", Cluster: "m1", JoinDir: dir, Timeout: time.Second,
		Bootstrap: func(server string, ca []byte, token string) (kubernetes.Interface, error) {
			m.used = server + " " + string(ca) + " " + token
			return m.cp, nil
		},
		Now: func() time.Time { return m.now },
		Out: &bytes.Buffer{},
	}
	return m
}

var joinFiles = map[string]string{"token": "abc123.0123456789abcdef\n", "ca.crt": "CA PEM", "server": "https://172.18.0.2:5443", "certificate-ttl": "24h0m0s"}

func approve(t *testing.T) func(*certv1.CertificateSigningRequest) {
	return func(csr *certv1.CertificateSigningRequest) {
		issue(t, csr, time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC), 24*time.Hour)
		csr.Status.Conditions = []certv1.CertificateSigningRequestCondition{{Type: certv1.CertificateApproved, Status: corev1.ConditionTrue}}
	}
}

func TestRegisterJoins(t *testing.T) {
	m := newMember(t, joinFiles, approve(t))
	require.NoError(t, m.reg.Run(context.Background()))
	require.Equal(t, "https://172.18.0.2:5443 CA PEM abc123.0123456789abcdef", m.used)

	require.Len(t, m.created, 1)
	csr := m.created[0]
	require.Equal(t, "karmada-agent-m1-abc123", csr.Name)
	require.Equal(t, certv1.KubeAPIServerClientSignerName, csr.Spec.SignerName)
	require.Equal(t, int32(86400), *csr.Spec.ExpirationSeconds)
	block, _ := pem.Decode(csr.Spec.Request)
	req, err := x509.ParseCertificateRequest(block.Bytes)
	require.NoError(t, err)
	require.Equal(t, "system:karmada:agent:m1", req.Subject.CommonName)
	require.Equal(t, []string{"system:karmada:agents"}, req.Subject.Organization)
	require.Empty(t, req.DNSNames)

	// What the agent reads, as karmadactl register writes it: its user named for the member.
	s, err := m.member.CoreV1().Secrets("karmada-system").Get(context.Background(), KubeconfigSecret, metav1.GetOptions{})
	require.NoError(t, err)
	cfg, err := clientcmd.Load(s.Data[KubeconfigSecret])
	require.NoError(t, err)
	require.Equal(t, "m1", cfg.Contexts[cfg.CurrentContext].AuthInfo)
	require.Equal(t, "https://172.18.0.2:5443", cfg.Clusters[cfg.Contexts[cfg.CurrentContext].Cluster].Server)
	require.NotEmpty(t, cfg.AuthInfos["m1"].ClientKeyData)
	_, ok := agentCertificate(s.Data[KubeconfigSecret], "system:karmada:agent:m1")
	require.True(t, ok)

	t.Run("leaves a certificate with a while to run alone", func(t *testing.T) {
		m.created = nil
		require.NoError(t, m.reg.Run(context.Background()))
		require.Empty(t, m.created)
	})
	t.Run("leaves a certificate with two minutes to run to the agent, which renews it", func(t *testing.T) {
		now := m.now
		m.now = m.now.Add(24*time.Hour - 2*time.Minute)
		m.created = nil
		require.NoError(t, m.reg.Run(context.Background()))
		require.Empty(t, m.created)
		m.now = now
	})
	t.Run("refuses to use a token twice", func(t *testing.T) {
		m.now = m.now.Add(24*time.Hour - 10*time.Second)
		require.ErrorContains(t, m.reg.Run(context.Background()), "join token abc123 has been used already")
	})
	t.Run("asks again once the certificate is near its end, with a fresh token", func(t *testing.T) {
		require.NoError(t, os.WriteFile(filepath.Join(m.reg.JoinDir, "token"), []byte("xyz789.0123456789abcdef"), 0o600))
		m.created = nil
		require.NoError(t, m.reg.Run(context.Background()))
		require.Len(t, m.created, 1)
		require.Equal(t, "karmada-agent-m1-xyz789", m.created[0].Name)
	})
}

func TestRegisterAsksForTheHubsLifetime(t *testing.T) {
	files := map[string]string{"token": "abc123.0123456789abcdef", "ca.crt": "CA PEM", "server": "https://cp:5443", "certificate-ttl": "10m0s"}
	m := newMember(t, files, approve(t))
	require.NoError(t, m.reg.Run(context.Background()))
	require.Equal(t, int32(600), *m.created[0].Spec.ExpirationSeconds)
}

func TestRegisterRefuses(t *testing.T) {
	t.Run("with no join Secret, naming the hub's", func(t *testing.T) {
		m := newMember(t, nil, approve(t))
		err := m.reg.Run(context.Background())
		require.ErrorContains(t, err, "copy karmada-system/karmada-join-m1 from the hub")
		require.Empty(t, m.created)
	})
	t.Run("when the registrar denies it, with its reason", func(t *testing.T) {
		m := newMember(t, joinFiles, func(csr *certv1.CertificateSigningRequest) {
			csr.Status.Conditions = []certv1.CertificateSigningRequestCondition{{Type: certv1.CertificateDenied, Status: corev1.ConditionTrue, Message: "no member-grant names m1"}}
		})
		require.ErrorContains(t, m.reg.Run(context.Background()), "no member-grant names m1")
	})
	t.Run("when nothing answers, naming the grant", func(t *testing.T) {
		m := newMember(t, joinFiles, func(*certv1.CertificateSigningRequest) {})
		real := time.Now()
		m.reg.Now = func() time.Time { return m.now.Add(time.Since(real)) }
		require.ErrorContains(t, m.reg.Run(context.Background()), "is a member-grant named m1 on the hub")
	})
}

func TestWatchRestartsThePodOnARenewedCertificate(t *testing.T) {
	m := newMember(t, joinFiles, approve(t))
	require.NoError(t, m.reg.Run(context.Background()))
	_, err := m.member.CoreV1().Pods("karmada-system").Create(context.Background(), &corev1.Pod{ObjectMeta: metav1.ObjectMeta{Name: "karmada-agent-abc", Namespace: "karmada-system"}}, metav1.CreateOptions{})
	require.NoError(t, err)

	done := make(chan error)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go func() { done <- m.reg.Watch(ctx, "karmada-agent-abc", 10*time.Millisecond) }()
	time.Sleep(50 * time.Millisecond)
	_, err = m.member.CoreV1().Pods("karmada-system").Get(context.Background(), "karmada-agent-abc", metav1.GetOptions{})
	require.NoError(t, err, "the pod stays while the certificate is the one it started with")

	// The agent renews: the Secret holds a new certificate.
	require.NoError(t, os.WriteFile(filepath.Join(m.reg.JoinDir, "token"), []byte("xyz789.0123456789abcdef"), 0o600))
	m.now = m.now.Add(24 * time.Hour)
	require.NoError(t, m.reg.Run(context.Background()))
	select {
	case err := <-done:
		require.NoError(t, err)
	case <-time.After(2 * time.Second):
		t.Fatal("Watch never restarted the pod")
	}
	_, err = m.member.CoreV1().Pods("karmada-system").Get(context.Background(), "karmada-agent-abc", metav1.GetOptions{})
	require.Error(t, err)
}

// An agent down past its certificate's end crashes on Unauthorized, and a container restart never runs the register
// step again: the watcher restarts the pod, so the step asks with whatever token is there.
func TestWatchRestartsThePodOnAnExpiredCertificate(t *testing.T) {
	m := newMember(t, joinFiles, approve(t))
	require.NoError(t, m.reg.Run(context.Background()))
	_, err := m.member.CoreV1().Pods("karmada-system").Create(context.Background(), &corev1.Pod{ObjectMeta: metav1.ObjectMeta{Name: "karmada-agent-abc", Namespace: "karmada-system"}}, metav1.CreateOptions{})
	require.NoError(t, err)
	m.now = m.now.Add(24*time.Hour + time.Minute)

	done := make(chan error)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go func() { done <- m.reg.Watch(ctx, "karmada-agent-abc", 10*time.Millisecond) }()
	select {
	case err := <-done:
		require.NoError(t, err)
	case <-time.After(2 * time.Second):
		t.Fatal("Watch never restarted the pod")
	}
	_, err = m.member.CoreV1().Pods("karmada-system").Get(context.Background(), "karmada-agent-abc", metav1.GetOptions{})
	require.Error(t, err)
	require.Contains(t, m.reg.Out.(*bytes.Buffer).String(), "the agent's certificate ran out")
}
