info: """
	policy-controller checks the pods of every namespace but the system ones against the image policies you write
	(sigstore/v1alpha1/image-policy components, in Applications in vela-system). With failurePolicy Fail, pods in
	scope can't start while no webhook pod runs. If Kyverno or another admission controller already verifies image
	signatures here, both now check the same images: keep one. See https://kubevela.io/addons/catalog/sigstore/guide
	"""
notes: (info)
