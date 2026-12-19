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

// Package karmada is the karmada addon's registrar, which joins member clusters to a Karmada control plane in pull
// mode, and the register step each member runs. Both run from the addon-migrate image.
package karmada

import (
	"crypto/x509"
	"encoding/pem"
	"fmt"
	"regexp"
	"strings"
	"time"

	certv1 "k8s.io/api/certificates/v1"
)

const (
	// AgentUserPrefix starts the user name a member's karmada-agent has in the control plane.
	AgentUserPrefix = "system:karmada:agent:"
	// AgentGroup is the one organization an agent's certificate carries.
	AgentGroup = "system:karmada:agents"
	// BootstrapUserPrefix starts the user name of a bootstrap token.
	BootstrapUserPrefix = "system:bootstrap:"
	// BootstrapGroupPrefix starts the group a member's join token puts its user in; the member's name follows.
	BootstrapGroupPrefix = "system:bootstrappers:karmada:"
	// JoinCSRPrefix starts the name of the CSR a member's register step makes with its join token.
	JoinCSRPrefix = "karmada-agent-"
	// ExpirySlack is how far past the agents' certificate lifetime a request may ask for: the signer backdates a
	// certificate by five minutes, and the agent asks for its old certificate's whole span when it renews.
	ExpirySlack = 15 * time.Minute
)

// renewalSuffix is what follows the member's name in a renewal's name, as karmada-agent makes it: a hyphen and five
// random characters.
var renewalSuffix = regexp.MustCompile(`^-[a-z0-9]{5}$`)

// Verdict is what the registrar does with a CSR: approve it, deny it with a reason, or leave it to someone else.
type Verdict struct {
	Approve bool
	Deny    bool
	Member  string
	Reason  string
}

func deny(member, format string, a ...interface{}) Verdict {
	return Verdict{Deny: true, Member: member, Reason: fmt.Sprintf(format, a...)}
}

// Decide is the registrar's whole rule for a certificate signing request in the control plane. It approves only a
// client certificate for system:karmada:agent:<member>, in system:karmada:agents alone, with no other names, for a
// granted member, asked for either with that member's live join token under the name the register step gives it, or
// by that member's agent renewing itself. It denies anything else that would carry an agent's identity or comes from
// a bootstrap token, and leaves every other CSR alone. tokens are the live join tokens, by token ID, to the member
// each was issued for.
func Decide(csr *certv1.CertificateSigningRequest, granted map[string]bool, tokens map[string]string, maxTTL time.Duration) Verdict {
	if len(csr.Status.Certificate) > 0 {
		return Verdict{}
	}
	for _, c := range csr.Status.Conditions {
		if c.Type == certv1.CertificateApproved || c.Type == certv1.CertificateDenied || c.Type == certv1.CertificateFailed {
			return Verdict{}
		}
	}

	user := csr.Spec.Username
	req, parseErr := parseRequest(csr.Spec.Request)
	agentish := strings.HasPrefix(user, BootstrapUserPrefix) || strings.HasPrefix(user, AgentUserPrefix)
	if parseErr == nil && !agentish {
		agentish = strings.HasPrefix(req.Subject.CommonName, AgentUserPrefix) || contains(req.Subject.Organization, AgentGroup)
	}
	for _, g := range csr.Spec.Groups {
		if strings.HasPrefix(g, BootstrapGroupPrefix) {
			agentish = true
		}
	}
	if !agentish {
		return Verdict{}
	}

	// Who it is for: the member a join token was issued for, or the agent renewing its own certificate.
	var member string
	switch {
	case strings.HasPrefix(user, BootstrapUserPrefix):
		id := strings.TrimPrefix(user, BootstrapUserPrefix)
		m, ok := tokens[id]
		if !ok {
			return deny("", "%s is no join token the registrar has live", user)
		}
		member = m
		if !contains(csr.Spec.Groups, BootstrapGroupPrefix+member) {
			return deny(member, "%s is not in %s%s, the group its token was issued with", user, BootstrapGroupPrefix, member)
		}
		if csr.Name != JoinCSRPrefix+member+"-"+id {
			return deny(member, "a join for %s is named %s%s-%s, not %s", member, JoinCSRPrefix, member, id, csr.Name)
		}
	case strings.HasPrefix(user, AgentUserPrefix):
		member = strings.TrimPrefix(user, AgentUserPrefix)
		if !strings.HasPrefix(csr.Name, member) || !renewalSuffix.MatchString(strings.TrimPrefix(csr.Name, member)) {
			return deny(member, "a renewal for %s is named %s-<five characters>, not %s", member, member, csr.Name)
		}
	default:
		return deny("", "%s asked for a Karmada agent's identity, which only a member's join token or its own agent may ask for", user)
	}

	if !granted[member] {
		return deny(member, "no member-grant names %s", member)
	}
	if csr.Spec.SignerName != certv1.KubeAPIServerClientSignerName {
		return deny(member, "signer %s: an agent's certificate is signed by %s", csr.Spec.SignerName, certv1.KubeAPIServerClientSignerName)
	}
	if parseErr != nil {
		return deny(member, "the request is not a certificate request: %v", parseErr)
	}
	if want := AgentUserPrefix + member; req.Subject.CommonName != want {
		return deny(member, "common name %q: %s's certificate is for %q", req.Subject.CommonName, member, want)
	}
	if len(req.Subject.Organization) != 1 || req.Subject.Organization[0] != AgentGroup {
		return deny(member, "organization %q: an agent's certificate carries %q alone", req.Subject.Organization, AgentGroup)
	}
	if len(req.DNSNames)+len(req.IPAddresses)+len(req.EmailAddresses)+len(req.URIs) > 0 {
		return deny(member, "the request names other identities (subject alternative names): an agent's certificate has none")
	}
	if err := req.CheckSignature(); err != nil {
		return deny(member, "the request's signature does not check: %v", err)
	}
	client := false
	for _, u := range csr.Spec.Usages {
		switch u {
		case certv1.UsageClientAuth:
			client = true
		case certv1.UsageDigitalSignature, certv1.UsageKeyEncipherment:
		default:
			return deny(member, "usage %q: an agent's certificate is for client auth alone", u)
		}
	}
	if !client {
		return deny(member, "the request leaves out client auth, the one use an agent's certificate has")
	}
	if csr.Spec.ExpirationSeconds == nil {
		return deny(member, "the request sets no expirationSeconds: an agent's certificate lasts %s at most", maxTTL)
	}
	if got := time.Duration(*csr.Spec.ExpirationSeconds) * time.Second; got > maxTTL+ExpirySlack {
		return deny(member, "the request asks for %s: an agent's certificate lasts %s at most", got, maxTTL)
	}
	return Verdict{Approve: true, Member: member, Reason: fmt.Sprintf("member %s, granted, approved by the karmada addon's registrar", member)}
}

func parseRequest(data []byte) (*x509.CertificateRequest, error) {
	block, _ := pem.Decode(data)
	if block == nil || block.Type != "CERTIFICATE REQUEST" {
		return nil, fmt.Errorf("no PEM CERTIFICATE REQUEST block")
	}
	return x509.ParseCertificateRequest(block.Bytes)
}

func contains(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}
