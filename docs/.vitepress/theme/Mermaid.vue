<!-- Copyright (c) 2025-2026 linhisreal (ThisisLinh) -->
<!-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE. -->

<script setup lang="ts">
import { onMounted, ref, useId } from "vue"
import { renderDiagram } from "./mermaid"

const props = defineProps<{ code: string }>()

const svg = ref("")
const id = `mermaid-${useId().replace(/[^\w-]/g, "")}`

onMounted(async () => {
	svg.value = await renderDiagram(id, decodeURIComponent(props.code))
})
</script>

<template>
	<div class="mermaid" v-html="svg"></div>
</template>
