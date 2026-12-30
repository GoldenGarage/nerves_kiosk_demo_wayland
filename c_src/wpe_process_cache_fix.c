// SPDX-FileCopyrightText: None
// SPDX-License-Identifier: CC0-1.0

// Makes WebKit end a page's process when the kiosk leaves the page. It's loaded into Cog
// with LD_PRELOAD.
//
// WebKit keeps the processes of previous websites for five minutes, with all of their
// graphics memory, to open the websites faster next time. Only the "web browser" cache
// model does that, but WebKit 2.50 checks the model just once, when it creates its
// context. Cog can only change the model later, with --doc-viewer.
//
// This chooses the "document browser" model just before Cog creates the context. Unlike
// --doc-viewer, that model still has a cache for files on the disk.

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>

typedef size_t (*get_type_func_t)(void);
typedef void *(*class_ref_func_t)(size_t);
typedef void (*set_cache_model_func_t)(void *context, int model);

// From WebKitWebContext.h
#define WEBKIT_CACHE_MODEL_DOCUMENT_BROWSER 2

static void *find(void *handle, const char *name)
{
    void *function = dlsym(handle, name);

    if (!function) {
        fprintf(stderr, "wpe_process_cache_fix: can't find %s\n", name);
        abort();
    }
    return function;
}

// Called instead of the function with the same name in libWPEWebKit
__attribute__((visibility("default"))) size_t webkit_web_context_get_type(void)
{
    static bool done;
    static get_type_func_t get_type;

    if (!get_type)
        get_type = (get_type_func_t) find(RTLD_NEXT, "webkit_web_context_get_type");

    size_t type = get_type();

    if (!done) {
        done = true;
        // Initializes WebKit. The model is a global setting, so there's no context yet.
        ((class_ref_func_t) find(RTLD_DEFAULT, "g_type_class_ref"))(type);
        ((set_cache_model_func_t) find(RTLD_DEFAULT, "webkit_web_context_set_cache_model"))(
            NULL, WEBKIT_CACHE_MODEL_DOCUMENT_BROWSER);
    }
    return type;
}
