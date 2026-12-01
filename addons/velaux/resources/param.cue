package main

// param is parameter with an empty string read as unset, as the Helm chart
// reads it: a form may send "" for a field left blank.
param: {
	for k, v in parameter if (v & string) == _|_ {
		(k): v
	}
	for k, v in parameter if (v & string) != _|_ if v != "" {
		(k): v
	}
}
