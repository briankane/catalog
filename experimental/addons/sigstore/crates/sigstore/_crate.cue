// The crate shipped inside the sigstore addon. Users write sigstore/<line>/<name>.
crate:   "sigstore"
version: "1.0.0"
// policy-controller runs on the clusters of the addon's topology policy; the definitions are installed on the hub either way.
runtimeClusters: fromPolicy: "deploy-sigstore"
