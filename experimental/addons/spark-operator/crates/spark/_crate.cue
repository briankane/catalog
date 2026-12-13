// The crate shipped inside the spark-operator addon. Users write spark/<line>/<name>.
crate:   "spark"
version: "1.0.0"

// The addon places itself with two topology policies; the crate's definitions follow the operator, not the hub's
// resource tree rules.
runtimeClusters: fromPolicy: "deploy-spark-operator"
