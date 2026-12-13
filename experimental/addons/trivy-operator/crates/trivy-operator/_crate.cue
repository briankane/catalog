// The crate shipped inside the trivy-operator addon. Users write trivy-operator/<line>/<name>.
crate:   "trivy-operator"
version: "1.0.0"

// The addon places itself with two topology policies; the crate's definitions follow the operator, not the hub's
// resource tree rules.
runtimeClusters: fromPolicy: "deploy-trivy-operator"
