// The crate shipped inside the alloy addon. Users write alloy/<line>/<name>.
crate:   "alloy"
version: "1.0.0"

// The addon places itself with a topology policy per named cluster beside deploy-alloy; the traits follow Alloy.
runtimeClusters: fromPolicy: "deploy-alloy"
