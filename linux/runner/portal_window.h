#ifndef RUNNER_PORTAL_WINDOW_H_
#define RUNNER_PORTAL_WINDOW_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

void register_portal_window(FlBinaryMessenger* messenger, GtkWindow* parent);

#endif
