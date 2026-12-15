package main

import (
	"errors"
	"flag"
	"fmt"
	"log"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"

	"k8s.io/client-go/dynamic"
	"k8s.io/client-go/tools/clientcmd"
)

// Options are the connector's command-line settings.
type Options struct {
	Addr              string
	VelaUXURL         string
	ExcludeNamespaces []string
	// Source is connector, listing this cluster's Applications, or velaux, relaying VelaUX's catalog.
	Source string
	// VelaUXAPI is the VelaUX or Global Portal the relay reads, with VelaUXKeySecret's key.
	VelaUXAPI       string
	VelaUXKeySecret string
}

func parseOptions(args []string) (Options, error) {
	var o Options
	var exclude string
	fs := flag.NewFlagSet("backstage-connector", flag.ContinueOnError)
	fs.StringVar(&o.Addr, "addr", ":8080", "Address to serve on")
	fs.StringVar(&o.VelaUXURL, "velaux-url", "", "VelaUX base URL; when set, each System and Component links to its Application there")
	fs.StringVar(&exclude, "exclude-namespaces", "vela-system", "Comma-separated namespaces whose Applications are left out, such as the addons' own in vela-system; empty lists every namespace")
	fs.StringVar(&o.Source, "source", "connector", "Where the catalog comes from: connector lists this cluster's Applications; velaux relays VelaUX's catalog, a hub's or every hub of a Global Portal")
	fs.StringVar(&o.VelaUXAPI, "velaux-api", "", "With --source=velaux, the VelaUX or Global Portal address the relay reads, such as https://velaux-portal-server.vela-system.svc:8443")
	fs.StringVar(&o.VelaUXKeySecret, "velaux-key-secret", "", "With --source=velaux, the Secret holding the service key under key and optionally VelaUX's CA under ca.crt, as name (in the connector's namespace) or namespace/name; read again at most once a minute")
	if err := fs.Parse(args); err != nil {
		return Options{}, err
	}
	switch {
	case o.Source != "connector" && o.Source != "velaux":
		return Options{}, fmt.Errorf("--source %q: use connector or velaux", o.Source)
	case o.Source == "velaux" && (o.VelaUXAPI == "" || o.VelaUXKeySecret == ""):
		return Options{}, errors.New("--source=velaux needs --velaux-api and --velaux-key-secret")
	case o.Source == "connector" && (o.VelaUXAPI != "" || o.VelaUXKeySecret != ""):
		return Options{}, errors.New("--velaux-api and --velaux-key-secret are for --source=velaux")
	}
	if o.VelaUXAPI != "" {
		if u, err := url.Parse(o.VelaUXAPI); err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
			return Options{}, fmt.Errorf("--velaux-api %q is not an http(s) address", o.VelaUXAPI)
		}
	}
	for _, ns := range strings.Split(exclude, ",") {
		if ns = strings.TrimSpace(ns); ns != "" {
			o.ExcludeNamespaces = append(o.ExcludeNamespaces, ns)
		}
	}
	return o, nil
}

func main() {
	o, err := parseOptions(os.Args[1:])
	if errors.Is(err, flag.ErrHelp) {
		return
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}

	cfg, err := clientcmd.BuildConfigFromFlags("", os.Getenv("KUBECONFIG"))
	if err != nil {
		log.Fatal(err)
	}
	client, err := dynamic.NewForConfig(cfg)
	if err != nil {
		log.Fatal(err)
	}

	s := &Server{List: NewDynamicLister(client), VelaUXURL: o.VelaUXURL, ExcludeNamespaces: o.ExcludeNamespaces}
	if o.Source == "velaux" {
		ns, name := ownNamespace(), o.VelaUXKeySecret
		if i := strings.Index(name, "/"); i > 0 {
			ns, name = name[:i], name[i+1:]
		}
		s.Relay = &Relay{API: o.VelaUXAPI, SecretName: ns + "/" + name, ReadSecret: SecretReader(client, ns, name)}
		log.Println("relaying VelaUX's catalog from", o.VelaUXAPI)
	}
	log.Println("backstage-connector serving on", o.Addr)
	srv := &http.Server{Addr: o.Addr, Handler: s.Handler(), ReadHeaderTimeout: 10 * time.Second}
	log.Fatal(srv.ListenAndServe())
}

// ownNamespace is the namespace the connector runs in, vela-system where it cannot tell.
func ownNamespace() string {
	if b, err := os.ReadFile("/var/run/secrets/kubernetes.io/serviceaccount/namespace"); err == nil && strings.TrimSpace(string(b)) != "" {
		return strings.TrimSpace(string(b))
	}
	return "vela-system"
}
