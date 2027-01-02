{{/*
Istio Gateway API HTTPRoute and EnvoyFilter templates.
These helpers are independent of the Envoy Gateway templates and can render alongside them.

USAGE:
{{- include "harnesscommon.v2.renderIstioHTTPRoute" (dict "ctx" $) }}
or
{{- include "harnesscommon.v2.renderIstioHTTPRoute" (dict "ingress" .Values.other.ingress "ctx" $) }}
*/}}
{{- define "harnesscommon.v2.renderIstioHTTPRoute" }}
{{- $ := .ctx }}
{{- $ingress := $.Values.ingress | default dict }}
{{- if .ingress -}}
    {{- $ingress = .ingress }}
{{- end }}
{{- if dig "istio" "gatewayAPI" "enabled" false $.Values.global -}}
{{- $gatewayAPI := dig "istio" "gatewayAPI" dict $.Values.global -}}
{{- range $index, $object := $ingress.objects }}
{{- if eq (include "harnesscommon.utils.evalWhen" (dict "ctx" $ "when" (dig "when" dict $object)) | trim) "true" }}
{{- $baseRouteName := dig "name" ((cat (coalesce $ingress.name $.Values.nameOverride $.Chart.Name | trunc 63 | trimSuffix "-") "-" $index) | nospace) $object }}
{{- $routeName := printf "%s-istio" $baseRouteName }}
{{- $objectAnnotations := dig "annotations" dict $object }}
{{- if $objectAnnotations }}
{{- include "harnesscommon.v2.printIstioGatewayAPIMigrationSuggestions" (dict "ctx" $ "routeName" $baseRouteName "annotations" $objectAnnotations) }}
{{- end }}
{{- $maxRules := 16 }}
{{- $paths := $object.paths }}
{{- $numPaths := len $paths }}
{{- $numChunks := add1 (div (sub $numPaths 1) $maxRules) }}
{{- range $chunkIdx := until (int $numChunks) }}
{{- $start := mul $chunkIdx $maxRules }}
{{- $end := min (add $start $maxRules) $numPaths }}
{{- $chunkPaths := slice $paths (int $start) (int $end) }}
{{- $chunkRouteName := $routeName }}
{{- if gt $numChunks 1 }}
{{- $chunkRouteName = printf "%s-part-%d" $routeName $chunkIdx }}
{{- end }}
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: {{ $chunkRouteName }}
  namespace: {{ $.Release.Namespace }}
  {{- if $.Values.global.commonLabels }}
  labels:
    {{- include "harnesscommon.tplvalues.render" ( dict "value" $.Values.global.commonLabels "context" $ ) | nindent 4 }}
  {{- end }}
  annotations:
    {{- if $ingress.annotations }}
    {{- include "harnesscommon.tplvalues.render" (dict "value" $ingress.annotations "context" $) | nindent 4 }}
    {{- end }}
    {{- if $.Values.global.commonAnnotations }}
    {{- include "harnesscommon.tplvalues.render" ( dict "value" $.Values.global.commonAnnotations "context" $ ) | nindent 4 }}
    {{- end }}
    {{- if $.Values.global.ingress.objects.annotations }}
    {{- include "harnesscommon.tplvalues.render" (dict "value" $.Values.global.ingress.objects.annotations "context" $) | nindent 4 }}
    {{- end }}
    {{- range $ca := $object.conditionalAnnotations }}
        {{- $condition := "false" }}
        {{- if hasKey $ca "condition" }}
            {{- $condition = include "harnesscommon.utils.getValueFromKey" (dict "key" $ca.condition "context" $ ) }}
        {{- end }}
        {{- if eq $condition "true" }}
            {{- include "harnesscommon.tplvalues.render" (dict "value" $ca.annotations "context" $) | nindent 4 }}
        {{- end }}
    {{- end }}
spec:
  {{- if $gatewayAPI.parentRef }}
  {{- $parentRefNamespace := $gatewayAPI.parentRef.namespace | default $.Release.Namespace }}
  parentRefs:
    - name: {{ include "harnesscommon.tplvalues.render" ( dict "value" $gatewayAPI.parentRef.name "context" $) }}
      {{- if $parentRefNamespace }}
      namespace: {{ include "harnesscommon.tplvalues.render" ( dict "value" $parentRefNamespace "context" $) }}
      {{- end }}
      {{- if $gatewayAPI.parentRef.sectionName }}
      sectionName: {{ $gatewayAPI.parentRef.sectionName }}
      {{- end }}
      {{- if $gatewayAPI.parentRef.port }}
      port: {{ $gatewayAPI.parentRef.port }}
      {{- end }}
  {{- end }}
  {{- $hostnameList := list }}
  {{- if not $.Values.global.ingress.disableHostInIngress }}
    {{- range $.Values.global.ingress.hosts }}
      {{- if ne . "*" }}
        {{- $hostnameList = append $hostnameList . }}
      {{- end }}
    {{- end }}
    {{- $globalHTTPRoute := dig "httpRoute" dict $gatewayAPI }}
    {{- if $globalHTTPRoute.additionalHostnames }}
      {{- range $hostname := $globalHTTPRoute.additionalHostnames }}
        {{- if ne $hostname "*" }}
          {{- $hostnameList = append $hostnameList $hostname }}
        {{- end }}
      {{- end }}
    {{- end }}
    {{- $perRouteHTTPRoute := dig "istioGatewayAPI" dict $object }}
    {{- if $perRouteHTTPRoute.additionalHostnames }}
      {{- range $hostname := $perRouteHTTPRoute.additionalHostnames }}
        {{- if ne $hostname "*" }}
          {{- $hostnameList = append $hostnameList $hostname }}
        {{- end }}
      {{- end }}
    {{- end }}
  {{- end }}
  {{- if $hostnameList }}
  hostnames:
    {{- range $hostname := $hostnameList }}
    - {{ $hostname | quote }}
    {{- end }}
  {{- end }}
  rules:
    {{- range $idx := $chunkPaths }}
    {{- $serviceName := dig "backend" "service" "name" $.Chart.Name $idx }}
    {{- $servicePort := dig "istioGatewayAPI" "backend" "service" "port" (dig "istioGatewayAPI" "backend" "service" "port" (dig "backend" "service" "port" (dig "backend" "service" "port" $.Values.service.port $object) $idx) $object) $idx }}
    {{- $globalHTTPRoute := dig "httpRoute" dict $gatewayAPI }}
    {{- $perRouteHTTPRoute := dig "istioGatewayAPI" dict $object }}
    {{- $hasRequestHeaders := or (dig "requestHeaders" "set" list $globalHTTPRoute) (dig "requestHeaders" "add" list $globalHTTPRoute) (dig "requestHeaders" "remove" list $globalHTTPRoute) (dig "requestHeaders" "set" list $perRouteHTTPRoute) (dig "requestHeaders" "add" list $perRouteHTTPRoute) (dig "requestHeaders" "remove" list $perRouteHTTPRoute) }}
    {{- $hasResponseHeaders := or (dig "responseHeaders" "set" list $globalHTTPRoute) (dig "responseHeaders" "add" list $globalHTTPRoute) (dig "responseHeaders" "remove" list $globalHTTPRoute) (dig "responseHeaders" "set" list $perRouteHTTPRoute) (dig "responseHeaders" "add" list $perRouteHTTPRoute) (dig "responseHeaders" "remove" list $perRouteHTTPRoute) }}
    {{- $useRegexAnn := false }}
    {{- if and $objectAnnotations (hasKey $objectAnnotations "nginx.ingress.kubernetes.io/use-regex") }}
      {{- if eq (lower (toString (index $objectAnnotations "nginx.ingress.kubernetes.io/use-regex"))) "true" }}
        {{- $useRegexAnn = true }}
      {{- end }}
    {{- end }}
    {{- $pathType := dig "pathType" "" $idx }}
    {{- $pathMatchType := "RegularExpression" }}
    {{- if $useRegexAnn }}
      {{- $pathMatchType = "RegularExpression" }}
    {{- else if eq $pathType "Prefix" }}
      {{- $pathMatchType = "PathPrefix" }}
    {{- end }}
    - matches:
        - path:
            type: {{ $pathMatchType }}
            value: {{ include "harnesscommon.tplvalues.render" ( dict "value" $idx.path "context" $) }}
      {{- if or $hasRequestHeaders $hasResponseHeaders }}
      filters:
        {{- if $hasRequestHeaders }}
        {{- $reqHeaders := dict }}
        {{- if $globalHTTPRoute.requestHeaders }}
          {{- $reqHeaders = $globalHTTPRoute.requestHeaders }}
        {{- end }}
        {{- if $perRouteHTTPRoute.requestHeaders }}
          {{- $reqHeaders = $perRouteHTTPRoute.requestHeaders }}
        {{- end }}
        - type: RequestHeaderModifier
          requestHeaderModifier:
            {{- if $reqHeaders.set }}
            set:
              {{- range $header := $reqHeaders.set }}
              - name: {{ $header.name | quote }}
                value: {{ $header.value | quote }}
              {{- end }}
            {{- end }}
            {{- if $reqHeaders.add }}
            add:
              {{- range $header := $reqHeaders.add }}
              - name: {{ $header.name | quote }}
                value: {{ $header.value | quote }}
              {{- end }}
            {{- end }}
            {{- if $reqHeaders.remove }}
            remove:
              {{- range $headerName := $reqHeaders.remove }}
              - {{ $headerName | quote }}
              {{- end }}
            {{- end }}
        {{- end }}
        {{- if $hasResponseHeaders }}
        {{- $respHeaders := dict }}
        {{- if $globalHTTPRoute.responseHeaders }}
          {{- $respHeaders = $globalHTTPRoute.responseHeaders }}
        {{- end }}
        {{- if $perRouteHTTPRoute.responseHeaders }}
          {{- $respHeaders = $perRouteHTTPRoute.responseHeaders }}
        {{- end }}
        - type: ResponseHeaderModifier
          responseHeaderModifier:
            {{- if $respHeaders.set }}
            set:
              {{- range $header := $respHeaders.set }}
              - name: {{ $header.name | quote }}
                value: {{ $header.value | quote }}
              {{- end }}
            {{- end }}
            {{- if $respHeaders.add }}
            add:
              {{- range $header := $respHeaders.add }}
              - name: {{ $header.name | quote }}
                value: {{ $header.value | quote }}
              {{- end }}
            {{- end }}
            {{- if $respHeaders.remove }}
            remove:
              {{- range $headerName := $respHeaders.remove }}
              - {{ $headerName | quote }}
              {{- end }}
            {{- end }}
        {{- end }}
      {{- end }}
      backendRefs:
        - name: {{ $serviceName }}
          port: {{ $servicePort }}
      {{- $readTimeout := dig "nginx.ingress.kubernetes.io/proxy-read-timeout" "" $objectAnnotations }}
      {{- $sendTimeout := dig "nginx.ingress.kubernetes.io/proxy-send-timeout" "" $objectAnnotations }}
      {{- $requestTimeout := $sendTimeout }}
      {{- if and $readTimeout $sendTimeout }}
        {{- if gt (int64 $readTimeout) (int64 $sendTimeout) }}
          {{- $requestTimeout = $readTimeout }}
        {{- end }}
      {{- end }}
      {{- if or $readTimeout $sendTimeout }}
      timeouts:
        {{- if $sendTimeout }}
        request: {{ printf "%ss" (toString $requestTimeout) }}
        {{- end }}
        {{- if $readTimeout }}
        backendRequest: {{ printf "%ss" (toString $readTimeout) }}
        {{- end }}
      {{- end }}
    {{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- include "harnesscommon.v2.renderIstioEnvoyFilter" . }}
{{- end }}

{{- define "harnesscommon.v2.renderIstioEnvoyFilter" }}
{{- $ := .ctx }}
{{- $ingress := $.Values.ingress | default dict }}
{{- if .ingress -}}
    {{- $ingress = .ingress }}
{{- end }}
{{- if dig "istio" "gatewayAPI" "enabled" false $.Values.global -}}
{{- $parentRef := $.Values.global.istio.gatewayAPI.parentRef -}}
{{- range $index, $object := $ingress.objects }}
{{- if eq (include "harnesscommon.utils.evalWhen" (dict "ctx" $ "when" (dig "when" dict $object)) | trim) "true" }}
{{- $objectAnnotations := dig "annotations" dict $object -}}
{{- $hasRewriteTarget := and $objectAnnotations (hasKey $objectAnnotations "nginx.ingress.kubernetes.io/rewrite-target") -}}
{{- $upstreamHost := coalesce (dig "istioGatewayAPI" "upstreamHostOverride" "" $object) (dig "istio" "gatewayAPI" "httpRoute" "upstreamHostOverride" "" $.Values.global) "" -}}
{{- if and $parentRef $parentRef.name (or $hasRewriteTarget $upstreamHost) }}
{{- $baseRouteName := dig "name" ((cat (coalesce $ingress.name $.Values.nameOverride $.Chart.Name | trunc 63 | trimSuffix "-") "-" $index) | nospace) $object }}
{{- $routeName := printf "%s-istio" $baseRouteName }}
{{- $maxRules := 16 }}
{{- $paths := $object.paths }}
{{- $numPaths := len $paths }}
{{- $numChunks := add1 (div (sub $numPaths 1) $maxRules) }}
{{- range $chunkIdx := until (int $numChunks) }}
{{- $start := mul $chunkIdx $maxRules }}
{{- $end := min (add $start $maxRules) $numPaths }}
{{- $chunkPaths := slice $paths (int $start) (int $end) }}
{{- $chunkRouteName := $routeName }}
{{- if gt $numChunks 1 }}
{{- $chunkRouteName = printf "%s-part-%d" $routeName $chunkIdx }}
{{- end }}
---
apiVersion: networking.istio.io/v1alpha3
kind: EnvoyFilter
metadata:
  name: {{ $chunkRouteName }}-filter
  namespace: {{ $parentRef.namespace | default $.Release.Namespace }}
  {{- if $.Values.global.commonLabels }}
  labels:
    {{- include "harnesscommon.tplvalues.render" ( dict "value" $.Values.global.commonLabels "context" $ ) | nindent 4 }}
  {{- end }}
  {{- if or $ingress.annotations $.Values.global.commonAnnotations $.Values.global.ingress.objects.annotations $object.conditionalAnnotations }}
  annotations:
    {{- if $ingress.annotations }}
    {{- include "harnesscommon.tplvalues.render" (dict "value" $ingress.annotations "context" $) | nindent 4 }}
    {{- end }}
    {{- if $.Values.global.commonAnnotations }}
    {{- include "harnesscommon.tplvalues.render" ( dict "value" $.Values.global.commonAnnotations "context" $ ) | nindent 4 }}
    {{- end }}
    {{- if $.Values.global.ingress.objects.annotations }}
    {{- include "harnesscommon.tplvalues.render" (dict "value" $.Values.global.ingress.objects.annotations "context" $) | nindent 4 }}
    {{- end }}
    {{- range $ca := $object.conditionalAnnotations }}
      {{- $condition := "false" }}
      {{- if hasKey $ca "condition" }}
        {{- $condition = include "harnesscommon.utils.getValueFromKey" (dict "key" $ca.condition "context" $ ) }}
      {{- end }}
      {{- if eq $condition "true" }}
        {{- include "harnesscommon.tplvalues.render" (dict "value" $ca.annotations "context" $) | nindent 4 }}
      {{- end }}
    {{- end }}
  {{- end }}
spec:
  targetRefs:
    - group: gateway.networking.k8s.io
      kind: Gateway
      name: {{ include "harnesscommon.tplvalues.render" ( dict "value" $parentRef.name "context" $) }}
  configPatches:
    {{- range $ruleIndex, $idx := $chunkPaths }}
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
          route:
            {{- if $upstreamHost }}
            host_rewrite_literal: {{ include "harnesscommon.tplvalues.render" (dict "value" $upstreamHost "context" $) | quote }}
            {{- end }}
            {{- if $hasRewriteTarget }}
            regex_rewrite:
              pattern:
                regex: {{ include "harnesscommon.tplvalues.render" (dict "value" $idx.path "context" $) | quote }}
              substitution: {{ include "harnesscommon.tplvalues.render" (dict "value" (regexReplaceAll "\\$" (get $objectAnnotations "nginx.ingress.kubernetes.io/rewrite-target") "\\") "context" $) | quote }}
            {{- end }}
    {{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
