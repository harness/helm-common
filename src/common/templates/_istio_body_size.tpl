{{/* Convert an nginx size (bytes, k, m, or g) to bytes. */}}
{{- define "harnesscommon.v2.nginxBodySizeBytes" -}}
{{- $raw := lower (trim (toString .)) -}}
{{- if not (regexMatch "^[0-9]+[kmg]?$" $raw) -}}
{{- fail (printf "invalid nginx body size %q: expected an integer followed by k, m, or g" $raw) -}}
{{- end -}}
{{- $number := regexReplaceAll "[^0-9]" $raw "" | int64 -}}
{{- $unit := regexReplaceAll "[0-9]" $raw "" -}}
{{- if eq $unit "k" -}}{{- $number = mul $number 1024 -}}{{- end -}}
{{- if eq $unit "m" -}}{{- $number = mul $number 1048576 -}}{{- end -}}
{{- if eq $unit "g" -}}{{- $number = mul $number 1073741824 -}}{{- end -}}
{{- printf "%d" $number -}}
{{- end -}}

{{/* Add a uniquely named Lua filter and enable it only on this object's routes. */}}
{{- define "harnesscommon.v2.renderIstioBodySize" }}
{{- $ := .ctx }}
{{- $ingress := $.Values.ingress | default dict }}
{{- if .ingress -}}{{- $ingress = .ingress }}{{- end }}
{{- if dig "istio" "gatewayAPI" "enabled" false $.Values.global -}}
{{- $parentRef := $.Values.global.istio.gatewayAPI.parentRef -}}
{{- range $index, $object := $ingress.objects }}
{{- if eq (include "harnesscommon.utils.evalWhen" (dict "ctx" $ "when" (dig "when" dict $object)) | trim) "true" }}
{{- $annotations := dig "annotations" dict $object -}}
{{- $bodySize := coalesce (dig "nginx.ingress.kubernetes.io/client-max-body-size" "" $annotations) (dig "nginx.ingress.kubernetes.io/proxy-body-size" "" $annotations) "" -}}
{{- if and $parentRef $parentRef.name $bodySize }}
{{- $maxBytes := include "harnesscommon.v2.nginxBodySizeBytes" $bodySize | trim -}}
{{- if ne $maxBytes "0" }}
{{- $baseRouteName := dig "name" ((cat (coalesce $ingress.name $.Values.nameOverride $.Chart.Name | trunc 63 | trimSuffix "-") "-" $index) | nospace) $object }}
{{- $routeName := printf "%s-istio" $baseRouteName }}
{{- $maxRules := 16 }}
{{- $paths := $object.paths }}
{{- $numChunks := add1 (div (sub (len $paths) 1) $maxRules) }}
{{- range $chunkIdx := until (int $numChunks) }}
{{- $start := mul $chunkIdx $maxRules }}
{{- $end := min (add $start $maxRules) (len $paths) }}
{{- $chunkPaths := slice $paths (int $start) (int $end) }}
{{- $chunkRouteName := $routeName }}
{{- if gt $numChunks 1 }}{{- $chunkRouteName = printf "%s-part-%d" $routeName $chunkIdx }}{{- end }}
{{- $filterName := printf "harness.nginx.body_size.%s" $chunkRouteName }}
---
apiVersion: networking.istio.io/v1alpha3
kind: EnvoyFilter
metadata:
  name: {{ printf "%s-body-size" $chunkRouteName | trunc 63 | trimSuffix "-" }}
  namespace: {{ $parentRef.namespace | default $.Release.Namespace }}
  {{- if $.Values.global.commonLabels }}
  labels:
    {{- include "harnesscommon.tplvalues.render" (dict "value" $.Values.global.commonLabels "context" $) | nindent 4 }}
  {{- end }}
  {{- if $.Values.global.commonAnnotations }}
  annotations:
    {{- include "harnesscommon.tplvalues.render" (dict "value" $.Values.global.commonAnnotations "context" $) | nindent 4 }}
  {{- end }}
spec:
  targetRefs:
    - group: gateway.networking.k8s.io
      kind: Gateway
      name: {{ include "harnesscommon.tplvalues.render" (dict "value" $parentRef.name "context" $) }}
  configPatches:
    - applyTo: HTTP_FILTER
      match:
        context: GATEWAY
        listener:
          filterChain:
            filter:
              name: envoy.filters.network.http_connection_manager
              subFilter:
                name: envoy.filters.http.router
      patch:
        operation: INSERT_BEFORE
        value:
          name: {{ $filterName }}
          typed_config:
            "@type": type.googleapis.com/envoy.extensions.filters.http.lua.v3.Lua
            default_source_code:
              inline_string: |
                function envoy_on_request(request_handle)
                end
    {{- range $ruleIndex, $path := $chunkPaths }}
    - applyTo: HTTP_ROUTE
      match:
        context: GATEWAY
        routeConfiguration:
          vhost:
            route:
              name: {{ printf "%s.%s.%d" $.Release.Namespace $chunkRouteName $ruleIndex | quote }}
      patch:
        operation: MERGE
        value:
          typed_per_filter_config:
            {{ $filterName }}:
              "@type": type.googleapis.com/envoy.extensions.filters.http.lua.v3.LuaPerRoute
              source_code:
                inline_string: |
                  function envoy_on_request(request_handle)
                    local max_bytes = {{ $maxBytes }}
                    local function reject_request()
                      request_handle:respond({[":status"] = "413", ["content-type"] = "text/plain"}, "Request body too large")
                    end
                    local content_length = request_handle:headers():get("content-length")
                    if content_length and tonumber(content_length) and tonumber(content_length) > max_bytes then
                      reject_request()
                      return
                    end
                    local total = 0
                    for chunk in request_handle:bodyChunks() do
                      total = total + chunk:length()
                      if total > max_bytes then
                        reject_request()
                        return
                      end
                    end
                  end
    {{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
