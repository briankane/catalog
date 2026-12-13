// The crate shipped inside the sealed-secrets addon. Users write sealed-secrets/<line>/<name>.
crate:   "sealed-secrets"
version: "1.0.0"
// The definition goes where the controllers run, not only to the hub where the tree rule goes.
runtimeClusters: fromPolicy: "sealed-secrets-clusters"
