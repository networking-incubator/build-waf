# FBC fragment for web-application-firewall (OCP v5.0)

This directory contains the file-based catalog (FBC) fragment for the
web-application-firewall operator, targeting OpenShift Container Platform
v5.0.

## Directory structure

```
images/catalog/v5-0/
  Containerfile               # Builds the FBC fragment image
  catalog-template.yaml       # Declarative source of truth (olm.template.basic)
  web-application-firewall/   # Rendered catalog consumed by opm at image build time
    catalog.json              # Pre-rendered FBC (commit after rendering)
```

`catalog-template.yaml` is the input; `web-application-firewall/catalog.json`
is the rendered output that the Containerfile copies into the image.

## Updating the catalog for a new bundle version

1. Edit `catalog-template.yaml`: add or update the bundle image digest and
   channel entries.

2. Render the catalog locally:

   ```bash
   opm alpha render-template basic \
     --migrate-level=bundle-object-to-csv-metadata \
     images/catalog/v5-0/catalog-template.yaml \
     -o json > images/catalog/v5-0/web-application-firewall/catalog.json
   ```

3. If you rendered using a staging image reference, replace it with the
   production registry in the output:

   ```bash
   sed -i 's|registry.stage.redhat.io|registry.redhat.io|g' \
     images/catalog/v5-0/web-application-firewall/catalog.json
   ```

4. Validate the rendered catalog:

   ```bash
   opm validate images/catalog/v5-0/web-application-firewall/
   ```

5. Commit both `catalog-template.yaml` and the rendered `catalog.json`.

## Staging vs production registries

During development the bundle image may only be published to
`registry.stage.redhat.io`. Render using the staging reference (or the
quay.io Konflux mirror), then replace all staging references with
`registry.redhat.io` in the rendered output so the committed catalog
points at the production registry.

The `catalog-template.yaml` checked in should always use the production
`registry.redhat.io` reference, since that is the final desired state.

## images-mirror-set.yaml

The file `.tekton/images-mirror-set.yaml` defines an `ImageDigestMirrorSet`
that maps `registry.redhat.io/waf-1/waf-operator-bundle` to its Konflux
and staging mirrors. The `validate-fbc` pipeline task uses this IDMS to
locate mirror images during builds.

## Pipeline-based rendering

The `fbc-builder` pipeline supports rendering at build time via its
`opm-args` and `opm-output-path` parameters. When the bundle image is
available in a registry the pipeline can reach (e.g., after promotion to
production), set these in the PipelineRun definitions:

```yaml
- name: opm-args
  value:
    - alpha
    - render-template
    - basic
    - --migrate-level=bundle-object-to-csv-metadata
    - images/catalog/v5-0/catalog-template.yaml
- name: opm-output-path
  value: images/catalog/v5-0/web-application-firewall/catalog.json
```

Until then, pre-render locally and commit the result.

## Reference

- [Konflux OLM operator sample](https://github.com/konflux-ci/olm-operator-konflux-sample)
