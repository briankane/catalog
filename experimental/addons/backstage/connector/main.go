package main

import (
	"errors"
	"flag"
	"log"
	"net/http"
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
}

func parseOptions(args []string) (Options, error) {
	var o Options
	var exclude string
	fs := flag.NewFlagSet("backstage-connector", flag.ContinueOnError)
	fs.StringVar(&o.Addr, "addr", ":8080", "Address to serve on")
	fs.StringVar(&o.VelaUXURL, "velaux-url", "", "VelaUX base URL; when set, each System and Component links to its Application there")
	fs.StringVar(&exclude, "exclude-namespaces", "vela-system", "Comma-separated namespaces whose Applications are left out, such as the addons' own in vela-system; empty lists every namespace")
	if err := fs.Parse(args); err != nil {
		return Options{}, err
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
	log.Println("backstage-connector serving on", o.Addr)
	srv := &http.Server{Addr: o.Addr, Handler: s.Handler(), ReadHeaderTimeout: 10 * time.Second}
	log.Fatal(srv.ListenAndServe())
}
