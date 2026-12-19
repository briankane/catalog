---
title: Models
---

A vLLM model server loads its model from one of three places, given as its `model`:

| `model` | Where from | Needs |
| --- | --- | --- |
| `huggingFace` | Downloaded from Hugging Face when a pod starts, into its cache | The nodes reach huggingface.co |
| `volume` | A PersistentVolumeClaim in the Application's namespace, mounted read-only | The model's files on the claim |
| `image` | An OCI image holding the model's files, mounted read-only as an image volume | Kubernetes 1.35 or later, containerd 2.1 or later |

The simulator loads nothing: with `engine: simulator`, `model` only names what it answers as.

## Hugging Face

A gated model needs a Hugging Face token. The component never takes the token itself: make a Secret in the
Application's namespace and name it, and the model server reads it from there as `HF_TOKEN`.

```shell
kubectl -n ml create secret generic hf-token --from-literal=HF_TOKEN=<your token>
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: llama
  namespace: ml
spec:
  components:
    - name: llama
      type: llm-d/v1alpha1/inference-pool
    - name: llama-servers
      type: llm-d/v1alpha1/model-server
      properties:
        pool: llama
        gpus: 1
        model:
          huggingFace:
            id: meta-llama/Llama-3.1-8B-Instruct
            token:
              secret: hf-token
        vllm:
          maxModelLen: 8192
```

Each pod downloads the model into its cache, an `emptyDir` of 20Gi by default that goes with the pod. To keep it across
restarts, give `cache.claim` a PersistentVolumeClaim. `revision` pins the model's branch, tag or commit.

## A volume

A model already on a claim, such as one a Job downloaded once, mounts read-only at `/models`. `path` is the directory
in the claim holding it:

```yaml
    - name: qwen-servers
      type: llm-d/v1alpha1/model-server
      properties:
        pool: qwen
        engine: vllm-cpu
        model:
          volume:
            claim: models
            path: qwen2.5-0.5b-instruct
        servedName: qwen
```

With no Hugging Face id, clients ask for the model by `servedName`, or by the component's name without one.

## An OCI image

A model packed into an OCI image is pulled like any image, from your registry, with its pull secrets and its cache:

```yaml
    - name: qwen-servers
      type: llm-d/v1alpha1/model-server
      properties:
        pool: qwen
        gpus: 1
        model:
          image:
            reference: registry.example.com/models/qwen:2.5-0.5b
        servedName: qwen
```

This uses the ImageVolume feature, on by default from Kubernetes 1.35, and needs containerd 2.1 or later on the nodes.
The component refuses it on an older cluster. Most managed clusters on 1.35 have both; on 1.33 and 1.34 the feature is
off by default.

## Remote code

Some models ship Python that vLLM must run to load them (`--trust-remote-code`). It runs in the pod with the pod's
access, so the component asks for the model twice, once in `model` and once in `trustRemoteCodeFor`:

```yaml
        model:
          huggingFace:
            id: microsoft/Phi-3-mini-4k-instruct
        trustRemoteCode: true
        trustRemoteCodeFor: microsoft/Phi-3-mini-4k-instruct
```

`trustRemoteCodeFor` naming another model is refused, so changing the model turns remote code off until you name the
new one.

## An API key

`apiKey` names a Secret holding a key vLLM then requires of every request, as a bearer token. Like the Hugging Face
token, it's read from the Secret and never written into the Application.
