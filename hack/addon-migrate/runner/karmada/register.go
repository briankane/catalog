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
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"

	certv1 "k8s.io/api/certificates/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	"k8s.io/client-go/kubernetes"
	"k8s.io/client-go/rest"
	"k8s.io/client-go/tools/clientcmd"
	clientcmdapi "k8s.io/client-go/tools/clientcmd/api"
)

// KubeconfigSecret is the Secret on the member holding the agent's kubeconfig, under the key of the same name, as
// karmada-agent's certificate rotation reads and rewrites it.
const KubeconfigSecret = "karmada-kubeconfig"

// Register joins one member, on the member: it runs before the agent starts, and leaves at once if the agent's
// certificate still has a while to run. Otherwise it makes a key, asks the control plane for a certificate with the
// join token the member's admin copied in, and writes the agent's kubeconfig. The key never leaves the member.
type Register struct {
	Member    kubernetes.Interface
	Namespace string
	Cluster   string
	// Server, if set, is the control plane's address; otherwise the join Secret's.
	Server string
	// JoinDir holds the join Secret's keys as files: token, ca.crt, server and certificate-ttl.
	JoinDir string
	// Bootstrap is a client for the control plane that authenticates with a join token.
	Bootstrap func(server string, ca []byte, token string) (kubernetes.Interface, error)
	Timeout   time.Duration
	Now       func() time.Time
	Out       io.Writer
}

// MinLeft is how long a certificate must still run for the register step to leave it: the agent renews its own
// when a fifth is left, so anything still running is the agent's to renew.
const MinLeft = 30 * time.Second

// Run is the register step. It fails with what the member's admin must do, when it can't join.
func (r *Register) Run(ctx context.Context) error {
	user := AgentUserPrefix + r.Cluster
	if cur, err := r.Member.CoreV1().Secrets(r.Namespace).Get(ctx, KubeconfigSecret, metav1.GetOptions{}); err == nil {
		if until, ok := agentCertificate(cur.Data[KubeconfigSecret], user); ok && until.Sub(r.Now()) > MinLeft {
			fmt.Fprintf(r.Out, "%s holds a certificate for %s to %s: nothing to do\n", KubeconfigSecret, user, until.UTC().Format(time.RFC3339))
			return nil
		}
	} else if !apierrors.IsNotFound(err) {
		return fmt.Errorf("can't read %s/%s: %w", r.Namespace, KubeconfigSecret, err)
	}

	token := strings.TrimSpace(readFile(r.JoinDir, "token"))
	ca := []byte(readFile(r.JoinDir, "ca.crt"))
	server := r.Server
	if server == "" {
		server = strings.TrimSpace(readFile(r.JoinDir, "server"))
	}
	id, _, ok := strings.Cut(token, ".")
	if !ok || len(ca) == 0 || server == "" {
		return fmt.Errorf("%s has no live certificate and the join Secret holds no token, CA and server: copy karmada-system/karmada-join-%s from the hub into the join Secret, within the hour it lasts", r.Cluster, r.Cluster)
	}

	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return err
	}
	der, err := x509.CreateCertificateRequest(rand.Reader, &x509.CertificateRequest{
		Subject: pkix.Name{CommonName: user, Organization: []string{AgentGroup}},
	}, key)
	if err != nil {
		return err
	}
	cli, err := r.Bootstrap(server, ca, token)
	if err != nil {
		return err
	}
	name := JoinCSRPrefix + r.Cluster + "-" + id
	// The registrar refuses a request for longer than the control plane's agent certificates last, which the join
	// Secret carries.
	secs := int32(24 * time.Hour / time.Second)
	if ttl, err := time.ParseDuration(strings.TrimSpace(readFile(r.JoinDir, "certificate-ttl"))); err == nil && ttl > 0 {
		secs = int32(ttl / time.Second)
	}
	csr := &certv1.CertificateSigningRequest{
		ObjectMeta: metav1.ObjectMeta{Name: name},
		Spec: certv1.CertificateSigningRequestSpec{
			Request:           pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE REQUEST", Bytes: der}),
			SignerName:        certv1.KubeAPIServerClientSignerName,
			ExpirationSeconds: &secs,
			Usages:            []certv1.KeyUsage{certv1.UsageDigitalSignature, certv1.UsageKeyEncipherment, certv1.UsageClientAuth},
		},
	}
	// A CSR is for the key made with it, so a join token is good for one join.
	if _, err := cli.CertificatesV1().CertificateSigningRequests().Create(ctx, csr, metav1.CreateOptions{}); apierrors.IsAlreadyExists(err) {
		return fmt.Errorf("join token %s has been used already: copy a fresh one from the hub's karmada-system/karmada-join-%s", id, r.Cluster)
	} else if err != nil {
		return fmt.Errorf("the control plane at %s refused the join (the token may have run out: copy a fresh one from the hub): %w", server, err)
	}
	fmt.Fprintf(r.Out, "asked %s for a certificate for %s as %s\n", server, user, name)

	deadline := r.Now().Add(r.Timeout)
	var cert []byte
	for {
		got, err := cli.CertificatesV1().CertificateSigningRequests().Get(ctx, name, metav1.GetOptions{})
		if err == nil {
			for _, c := range got.Status.Conditions {
				if c.Type == certv1.CertificateDenied || c.Type == certv1.CertificateFailed {
					return fmt.Errorf("the control plane refused %s: %s", name, c.Message)
				}
			}
			if len(got.Status.Certificate) > 0 {
				cert = got.Status.Certificate
				break
			}
		}
		if r.Now().After(deadline) {
			return fmt.Errorf("no certificate for %s after %s: is a member-grant named %s on the hub, with the addon's registrar running?", name, r.Timeout, r.Cluster)
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(2 * time.Second):
		}
	}

	keyDER, err := x509.MarshalECPrivateKey(key)
	if err != nil {
		return err
	}
	cfg := clientcmdapi.NewConfig()
	ctxName := r.Cluster + "@karmada-apiserver"
	cfg.Clusters["karmada-apiserver"] = &clientcmdapi.Cluster{Server: server, CertificateAuthorityData: ca}
	cfg.AuthInfos[r.Cluster] = &clientcmdapi.AuthInfo{
		ClientCertificateData: cert,
		ClientKeyData:         pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER}),
	}
	cfg.Contexts[ctxName] = &clientcmdapi.Context{Cluster: "karmada-apiserver", AuthInfo: r.Cluster}
	cfg.CurrentContext = ctxName
	out, err := clientcmd.Write(*cfg)
	if err != nil {
		return err
	}
	b, _ := json.Marshal(map[string]interface{}{"data": map[string][]byte{KubeconfigSecret: out}})
	if _, err := r.Member.CoreV1().Secrets(r.Namespace).Patch(ctx, KubeconfigSecret, types.MergePatchType, b, metav1.PatchOptions{}); err != nil {
		return fmt.Errorf("can't write %s/%s: %w", r.Namespace, KubeconfigSecret, err)
	}
	until, _ := notAfter(cert)
	fmt.Fprintf(r.Out, "joined as %s, with a certificate to %s\n", user, until.UTC().Format(time.RFC3339))
	return nil
}

// Watch runs beside the agent, which renews its certificate into the kubeconfig Secret but reads it only when it
// starts: once the Secret holds another certificate than the one the pod started with, Watch deletes the pod, so the
// agent's Deployment starts it again on the new one.
func (r *Register) Watch(ctx context.Context, pod string, every time.Duration) error {
	user := AgentUserPrefix + r.Cluster
	started := ""
	for {
		cur, err := r.Member.CoreV1().Secrets(r.Namespace).Get(ctx, KubeconfigSecret, metav1.GetOptions{})
		if err == nil {
			serial := certificateSerial(cur.Data[KubeconfigSecret], user)
			until, live := agentCertificate(cur.Data[KubeconfigSecret], user)
			why := ""
			switch {
			case live && !r.Now().Before(until):
				// A container restart never runs the register step again; a new pod does.
				why = fmt.Sprintf("the agent's certificate ran out at %s: restarting pod %s to join again", until.UTC().Format(time.RFC3339), pod)
			case started == "":
				started = serial
			case serial != "" && serial != started:
				why = fmt.Sprintf("the agent renewed its certificate: restarting pod %s on it", pod)
			}
			if why != "" {
				fmt.Fprintln(r.Out, why)
				if err := r.Member.CoreV1().Pods(r.Namespace).Delete(ctx, pod, metav1.DeleteOptions{}); err != nil && !apierrors.IsNotFound(err) {
					fmt.Fprintf(r.Out, "can't delete pod %s: %v\n", pod, err)
				} else {
					return nil
				}
			}
		}
		select {
		case <-ctx.Done():
			return nil
		case <-time.After(every):
		}
	}
}

func certificateSerial(kubeconfig []byte, user string) string {
	cfg, err := clientcmd.Load(kubeconfig)
	if err != nil {
		return ""
	}
	for _, a := range cfg.AuthInfos {
		block, _ := pem.Decode(a.ClientCertificateData)
		if block == nil {
			continue
		}
		if c, err := x509.ParseCertificate(block.Bytes); err == nil && c.Subject.CommonName == user {
			return c.SerialNumber.String()
		}
	}
	return ""
}

// agentCertificate is when the certificate in an agent kubeconfig runs out, if it is the given user's.
func agentCertificate(kubeconfig []byte, user string) (time.Time, bool) {
	if len(kubeconfig) == 0 {
		return time.Time{}, false
	}
	cfg, err := clientcmd.Load(kubeconfig)
	if err != nil {
		return time.Time{}, false
	}
	for _, a := range cfg.AuthInfos {
		block, _ := pem.Decode(a.ClientCertificateData)
		if block == nil {
			continue
		}
		c, err := x509.ParseCertificate(block.Bytes)
		if err == nil && c.Subject.CommonName == user {
			return c.NotAfter, true
		}
	}
	return time.Time{}, false
}

func readFile(dir, name string) string {
	b, err := os.ReadFile(filepath.Join(dir, name))
	if err != nil {
		return ""
	}
	return string(b)
}

// BootstrapClient is a client for the control plane that authenticates with a join token.
func BootstrapClient(server string, ca []byte, token string) (kubernetes.Interface, error) {
	return kubernetes.NewForConfig(&rest.Config{
		Host:            server,
		BearerToken:     token,
		TLSClientConfig: rest.TLSClientConfig{CAData: ca},
		Timeout:         20 * time.Second,
	})
}
