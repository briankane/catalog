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
	"flag"
	"fmt"
	"os"
	"os/signal"
	"syscall"
	"time"

	"k8s.io/client-go/dynamic"
	"k8s.io/client-go/kubernetes"
	"k8s.io/client-go/rest"
)

// RegistrarMain runs the registrar until it is stopped, a pass every interval.
//
//	migrate karmada-registrar -namespace karmada-system -control-plane karmada -cluster karmada -member-host 10.0.0.5
func RegistrarMain(args []string) int {
	fs := flag.NewFlagSet("karmada-registrar", flag.ContinueOnError)
	r := &Registrar{Now: time.Now, Out: os.Stdout, Connect: Connect}
	interval := fs.Duration("interval", 15*time.Second, "time between passes")
	fs.StringVar(&r.Namespace, "namespace", "karmada-system", "the control plane's namespace, where the grants and join Secrets are")
	fs.StringVar(&r.ControlPlane, "control-plane", "karmada", "the Karmada custom resource's name")
	fs.StringVar(&r.Cluster, "cluster", "karmada", "the KubeVela cluster the control plane is registered as")
	fs.StringVar(&r.MemberHost, "member-host", "", "the name or address members reach a NodePort or LoadBalancer control plane at")
	fs.DurationVar(&r.KubeVelaTTL, "kubevela-token-ttl", time.Hour, "how long KubeVela's token lasts")
	fs.DurationVar(&r.AgentTTL, "agent-certificate-ttl", 24*time.Hour, "how long an agent's certificate lasts")
	fs.BoolVar(&r.Applications, "applications", false, "copy the hub's Application CRD into the control plane")
	if err := fs.Parse(args); err != nil {
		return 2
	}
	cfg, err := rest.InClusterConfig()
	if err != nil {
		fmt.Fprintln(os.Stderr, "karmada-registrar:", err)
		return 1
	}
	r.Hub = kubernetes.NewForConfigOrDie(cfg)
	r.HubDynamic = dynamic.NewForConfigOrDie(cfg)
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer stop()
	for {
		if err := r.Sync(ctx); err != nil {
			r.logf("pass failed: %v", err)
		}
		select {
		case <-ctx.Done():
			return 0
		case <-time.After(*interval):
		}
	}
}

// RegisterMain runs the register step once.
//
//	migrate karmada-register -cluster m1 -namespace karmada-system -join /etc/karmada-join
//	migrate karmada-register -cluster m1 -watch-pod $(POD_NAME)
func RegisterMain(args []string) int {
	fs := flag.NewFlagSet("karmada-register", flag.ContinueOnError)
	r := &Register{Now: time.Now, Out: os.Stdout, Bootstrap: BootstrapClient}
	fs.StringVar(&r.Cluster, "cluster", "", "the member's name in Karmada (required)")
	fs.StringVar(&r.Namespace, "namespace", "karmada-system", "where the agent and its kubeconfig Secret are")
	fs.StringVar(&r.Server, "server", "", "the control plane's address, if not the join Secret's")
	fs.StringVar(&r.JoinDir, "join", "/etc/karmada-join", "the join Secret, mounted")
	fs.DurationVar(&r.Timeout, "timeout", 10*time.Minute, "how long to wait for the certificate")
	watch := fs.String("watch-pod", "", "watch the kubeconfig Secret instead, and delete this pod once the agent renews its certificate")
	if err := fs.Parse(args); err != nil || r.Cluster == "" {
		fmt.Fprintln(os.Stderr, "karmada-register: -cluster is required")
		return 2
	}
	cfg, err := rest.InClusterConfig()
	if err != nil {
		fmt.Fprintln(os.Stderr, "karmada-register:", err)
		return 1
	}
	r.Member = kubernetes.NewForConfigOrDie(cfg)
	if *watch != "" {
		ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
		defer stop()
		_ = r.Watch(ctx, *watch, 30*time.Second)
		<-ctx.Done()
		return 0
	}
	if err := r.Run(context.Background()); err != nil {
		fmt.Fprintln(os.Stderr, "karmada-register:", err)
		return 1
	}
	return 0
}
