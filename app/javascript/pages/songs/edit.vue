<script setup lang="ts">
import { Head, Link } from "@inertiajs/vue3"

import SongForm from "@/components/karaoke/SongForm.vue"
import { Button } from "@/components/ui/button"
import AppLayout from "@/layouts/AppLayout.vue"
import { songs as songsRoutes } from "@/routes"
import type { BreadcrumbItem, Song } from "@/types"

const props = defineProps<{ song: Song }>()

const breadcrumbs: BreadcrumbItem[] = [
  { title: "Songs", href: songsRoutes.index().url },
  { title: props.song.title, href: songsRoutes.show(props.song.slug).url },
  { title: "Edit", href: songsRoutes.edit(props.song.slug).url },
]
</script>

<template>
  <Head :title="`Edit ${song.title}`" />

  <AppLayout :breadcrumbs="breadcrumbs">
    <div class="p-4">
      <h1 class="mb-1 text-2xl font-bold">Edit song</h1>
      <p v-if="!song.owned" class="text-muted-foreground mb-4 text-sm">
        {{ song.owner_name }}&rsquo;s song, shared with your group &mdash; your
        changes are saved for everyone in it.
      </p>
      <div v-else class="mb-3" />
      <SongForm
        :song="song"
        :action="songsRoutes.update(song.slug)"
        submit-label="Save changes"
      >
        <template #extra-actions>
          <Link :href="songsRoutes.show(song.slug)"
            ><Button type="button" variant="outline">Cancel</Button></Link
          >
        </template>
      </SongForm>
    </div>
  </AppLayout>
</template>
