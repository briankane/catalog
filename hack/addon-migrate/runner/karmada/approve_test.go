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
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	certv1 "k8s.io/api/certificates/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

// request is a PEM certificate request for subject, with the SANs given.
func request(t *testing.T, cn string, orgs []string, dns ...string) []byte {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	require.NoError(t, err)
	tpl := &x509.CertificateRequest{Subject: pkix.Name{CommonName: cn, Organization: orgs}, DNSNames: dns}
	der, err := x509.CreateCertificateRequest(rand.Reader, tpl, key)
	require.NoError(t, err)
	return pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE REQUEST", Bytes: der})
}

func secs(d time.Duration) *int32 {
	s := int32(d / time.Second)
	return &s
}

// joinCSR is the CSR m1's register step makes with its join token abc123.
func joinCSR(t *testing.T) *certv1.CertificateSigningRequest {
	return &certv1.CertificateSigningRequest{
		ObjectMeta: metav1.ObjectMeta{Name: "karmada-agent-m1-abc123"},
		Spec: certv1.CertificateSigningRequestSpec{
			Username:          "system:bootstrap:abc123",
			Groups:            []string{"system:bootstrappers", "system:bootstrappers:karmada:m1", "system:authenticated"},
			Request:           request(t, "system:karmada:agent:m1", []string{"system:karmada:agents"}),
			SignerName:        certv1.KubeAPIServerClientSignerName,
			ExpirationSeconds: secs(24 * time.Hour),
			Usages:            []certv1.KeyUsage{certv1.UsageDigitalSignature, certv1.UsageKeyEncipherment, certv1.UsageClientAuth},
		},
	}
}

// renewalCSR is the CSR m1's agent makes to renew its own certificate.
func renewalCSR(t *testing.T) *certv1.CertificateSigningRequest {
	c := joinCSR(t)
	c.Name = "m1-x7k2q"
	c.Spec.Username = "system:karmada:agent:m1"
	c.Spec.Groups = []string{"system:karmada:agents", "system:authenticated"}
	c.Spec.ExpirationSeconds = secs(24*time.Hour + 5*time.Minute)
	return c
}

var (
	grantedM1 = map[string]bool{"m1": true, "m2": true}
	tokensM1  = map[string]string{"abc123": "m1", "def456": "m2"}
)

func TestDecideApproves(t *testing.T) {
	t.Run("a join with the member's own live token, under the register step's name", func(t *testing.T) {
		v := Decide(joinCSR(t), grantedM1, tokensM1, 24*time.Hour)
		require.True(t, v.Approve, v.Reason)
		require.Equal(t, "m1", v.Member)
	})
	t.Run("an agent renewing its own certificate for its old certificate's span", func(t *testing.T) {
		v := Decide(renewalCSR(t), grantedM1, tokensM1, 24*time.Hour)
		require.True(t, v.Approve, v.Reason)
	})
	t.Run("a request without key encipherment", func(t *testing.T) {
		c := joinCSR(t)
		c.Spec.Usages = []certv1.KeyUsage{certv1.UsageDigitalSignature, certv1.UsageClientAuth}
		require.True(t, Decide(c, grantedM1, tokensM1, 24*time.Hour).Approve)
	})
}

func TestDecideRefuses(t *testing.T) {
	cases := []struct {
		name   string
		change func(*certv1.CertificateSigningRequest)
		reason string
	}{
		{"the bootstrap-to-admin path: a join token asking for the rbac-generator identity", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Request = request(t, "system:karmada:agent:rbac-generator", []string{"system:karmada:agents"})
		}, `common name "system:karmada:agent:rbac-generator": m1's certificate is for "system:karmada:agent:m1"`},
		{"one member's token asking for another member's identity", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Request = request(t, "system:karmada:agent:m2", []string{"system:karmada:agents"})
		}, `common name "system:karmada:agent:m2"`},
		{"a token the registrar never issued", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Username = "system:bootstrap:zzz999"
			c.Name = "karmada-agent-m1-zzz999"
		}, "system:bootstrap:zzz999 is no join token the registrar has live"},
		{"a token outside its member's group", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Groups = []string{"system:bootstrappers", "system:bootstrappers:karmada:m2"}
		}, "is not in system:bootstrappers:karmada:m1"},
		{"a join under another name", func(c *certv1.CertificateSigningRequest) {
			c.Name = "anything"
		}, "a join for m1 is named karmada-agent-m1-abc123, not anything"},
		{"a member no grant names", func(c *certv1.CertificateSigningRequest) {}, "no member-grant names m1"},
		{"another signer", func(c *certv1.CertificateSigningRequest) {
			c.Spec.SignerName = "kubernetes.io/kube-apiserver-client-kubelet"
		}, "signer kubernetes.io/kube-apiserver-client-kubelet"},
		{"system:masters as well", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Request = request(t, "system:karmada:agent:m1", []string{"system:karmada:agents", "system:masters"})
		}, `system:masters`},
		{"no organization", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Request = request(t, "system:karmada:agent:m1", nil)
		}, "organization []"},
		{"other names beside the agent's", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Request = request(t, "system:karmada:agent:m1", []string{"system:karmada:agents"}, "evil.example")
		}, "subject alternative names"},
		{"a server certificate's use", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Usages = append(c.Spec.Usages, certv1.UsageServerAuth)
		}, `usage "server auth"`},
		{"no client auth", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Usages = []certv1.KeyUsage{certv1.UsageDigitalSignature}
		}, "leaves out client auth"},
		{"no expiry asked for", func(c *certv1.CertificateSigningRequest) {
			c.Spec.ExpirationSeconds = nil
		}, "sets no expirationSeconds"},
		{"twice the lifetime", func(c *certv1.CertificateSigningRequest) {
			c.Spec.ExpirationSeconds = secs(48 * time.Hour)
		}, "asks for 48h0m0s"},
		{"a year's certificate", func(c *certv1.CertificateSigningRequest) {
			c.Spec.ExpirationSeconds = secs(365 * 24 * time.Hour)
		}, "asks for 8760h0m0s"},
		{"no certificate request at all", func(c *certv1.CertificateSigningRequest) {
			c.Spec.Request = []byte("not a request")
		}, "not a certificate request"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := joinCSR(t)
			tc.change(c)
			granted := grantedM1
			if tc.reason == "no member-grant names m1" {
				granted = map[string]bool{"m2": true}
			}
			v := Decide(c, granted, tokensM1, 24*time.Hour)
			require.True(t, v.Deny, "not denied: %+v", v)
			require.False(t, v.Approve)
			require.Contains(t, v.Reason, tc.reason)
		})
	}

	t.Run("a renewal for another member", func(t *testing.T) {
		c := renewalCSR(t)
		c.Spec.Request = request(t, "system:karmada:agent:m2", []string{"system:karmada:agents"})
		require.Contains(t, Decide(c, grantedM1, tokensM1, 24*time.Hour).Reason, `common name "system:karmada:agent:m2"`)
	})
	t.Run("a renewal under another name", func(t *testing.T) {
		c := renewalCSR(t)
		c.Name = "m2-x7k2q"
		require.Contains(t, Decide(c, grantedM1, tokensM1, 24*time.Hour).Reason, "a renewal for m1 is named m1-<five characters>, not m2-x7k2q")
	})
	t.Run("a renewal by a member whose grant is gone", func(t *testing.T) {
		v := Decide(renewalCSR(t), map[string]bool{"m2": true}, tokensM1, 24*time.Hour)
		require.True(t, v.Deny)
		require.Contains(t, v.Reason, "no member-grant names m1")
	})
	t.Run("a renewal for longer than the lifetime the hub sets", func(t *testing.T) {
		v := Decide(renewalCSR(t), grantedM1, tokensM1, 10*time.Minute)
		require.True(t, v.Deny)
		require.Contains(t, v.Reason, "lasts 10m0s at most")
	})
	t.Run("anyone else asking for an agent's identity", func(t *testing.T) {
		c := joinCSR(t)
		c.Spec.Username = "system:serviceaccount:team-a:builder"
		c.Spec.Groups = []string{"system:serviceaccounts"}
		v := Decide(c, grantedM1, tokensM1, 24*time.Hour)
		require.True(t, v.Deny)
		require.Contains(t, v.Reason, "asked for a Karmada agent's identity")
	})
	t.Run("anyone else asking for the agents' group alone", func(t *testing.T) {
		c := joinCSR(t)
		c.Spec.Username = "jane"
		c.Spec.Groups = nil
		c.Spec.Request = request(t, "jane", []string{"system:karmada:agents"})
		require.True(t, Decide(c, grantedM1, tokensM1, 24*time.Hour).Deny)
	})
}

func TestDecideLeavesAlone(t *testing.T) {
	t.Run("a CSR that has nothing to do with Karmada's agents", func(t *testing.T) {
		c := joinCSR(t)
		c.Spec.Username = "jane"
		c.Spec.Groups = nil
		c.Spec.Request = request(t, "jane", []string{"developers"})
		v := Decide(c, grantedM1, tokensM1, 24*time.Hour)
		require.False(t, v.Approve)
		require.False(t, v.Deny)
	})
	t.Run("one already decided", func(t *testing.T) {
		c := joinCSR(t)
		c.Status.Conditions = []certv1.CertificateSigningRequestCondition{{Type: certv1.CertificateDenied, Status: corev1.ConditionTrue}}
		require.Equal(t, Verdict{}, Decide(c, grantedM1, tokensM1, 24*time.Hour))
	})
	t.Run("one already issued", func(t *testing.T) {
		c := joinCSR(t)
		c.Status.Certificate = []byte("x")
		require.Equal(t, Verdict{}, Decide(c, grantedM1, tokensM1, 24*time.Hour))
	})
}

func TestDecideRefusesAForgedSignature(t *testing.T) {
	c := joinCSR(t)
	block, _ := pem.Decode(c.Spec.Request)
	der := append([]byte{}, block.Bytes...)
	der[len(der)-3] ^= 0xff
	c.Spec.Request = pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE REQUEST", Bytes: der})
	v := Decide(c, grantedM1, tokensM1, 24*time.Hour)
	require.True(t, v.Deny, "%+v", v)
}
