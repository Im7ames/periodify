#include "portal_window.h"

#include <initializer_list>
#include <webkit2/webkit2.h>

namespace {
constexpr char kHome[] = "https://www.bromcomvle.com/";
constexpr char kTimetable[] = "https://www.bromcomvle.com/Timetable";
constexpr char kHomework[] = "https://www.bromcomvle.com/Homework";

struct PortalWindow {
  GtkWindow* parent;
  GtkWidget* dialog = nullptr;
  GtkLabel* instruction = nullptr;
  GtkLabel* origin = nullptr;
  WebKitWebView* view = nullptr;
  FlMethodCall* pending = nullptr;
  GCancellable* cancellation = nullptr;
  GtkWidget* background = nullptr;
  WebKitWebView* background_view = nullptr;
  FlMethodCall* background_call = nullptr;
  GCancellable* background_cancel = nullptr;
  guint background_timeout = 0;
};

const gchar* string_argument(FlMethodCall* call, const char* key) {
  FlValue* args = fl_method_call_get_args(call);
  if (fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return "";
  FlValue* value = fl_value_lookup_string(args, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(value)
             : "";
}

void complete(FlMethodCall* call, const gchar* uri, const gchar* source) {
  g_autoptr(FlValue) value = fl_value_new_map();
  fl_value_set_string_take(value, "url", fl_value_new_string(uri ? uri : ""));
  fl_value_set_string_take(value, "source", fl_value_new_string(source ? source : ""));
  fl_method_call_respond_success(call, value, nullptr);
}

bool can_extract(const gchar* url, bool homework_only = false) {
  if (!url) return false;
  g_autoptr(GUri) uri = g_uri_parse(url, G_URI_FLAGS_NONE, nullptr);
  if (!uri || g_strcmp0(g_uri_get_scheme(uri), "https") != 0 ||
      g_strcmp0(g_uri_get_host(uri), "www.bromcomvle.com") != 0 ||
      (g_uri_get_port(uri) != -1 && g_uri_get_port(uri) != 443)) return false;
  const gchar* path = g_uri_get_path(uri);
  return path && (g_ascii_strcasecmp(path, "/homework") == 0 ||
                  (!homework_only && g_ascii_strcasecmp(path, "/timetable") == 0));
}

void finish_background(PortalWindow* portal, const gchar* status,
                       const gchar* source = nullptr) {
  g_autoptr(FlMethodCall) call = g_steal_pointer(&portal->background_call);
  if (!call) return;
  if (portal->background_timeout) {
    g_source_remove(portal->background_timeout);
    portal->background_timeout = 0;
  }
  g_object_set_data(G_OBJECT(portal->background_view), "periodify-portal", nullptr);
  g_cancellable_cancel(portal->background_cancel);
  g_clear_object(&portal->background_cancel);
  GtkWidget* window = g_steal_pointer(&portal->background);
  portal->background_view = nullptr;
  gtk_widget_destroy(window);
  g_autoptr(FlValue) result = fl_value_new_map();
  fl_value_set_string_take(result, "status", fl_value_new_string(status));
  if (source) fl_value_set_string_take(result, "source", fl_value_new_string(source));
  fl_method_call_respond_success(call, result, nullptr);
}

void background_finished(GObject* object, GAsyncResult* result, gpointer) {
  g_autoptr(JSCValue) value = webkit_web_view_call_async_javascript_function_finish(
      WEBKIT_WEB_VIEW(object), result, nullptr);
  auto* portal = static_cast<PortalWindow*>(g_object_get_data(object, "periodify-portal"));
  if (!portal) return;
  g_autofree gchar* source =
      value && jsc_value_is_string(value) ? jsc_value_to_string(value) : nullptr;
  finish_background(portal, "finished", source);
}

void background_loaded(WebKitWebView* view, WebKitLoadEvent event, gpointer data) {
  auto* portal = static_cast<PortalWindow*>(data);
  if (event != WEBKIT_LOAD_FINISHED || !portal->background_call) return;
  if (!can_extract(webkit_web_view_get_uri(view), true)) {
    finish_background(portal, "signIn");
    return;
  }
  webkit_web_view_call_async_javascript_function(
      view, string_argument(portal->background_call, "script"), -1, nullptr,
      nullptr, nullptr, portal->background_cancel, background_finished, nullptr);
}

gboolean background_policy(WebKitWebView*, WebKitPolicyDecision* decision,
                           WebKitPolicyDecisionType type, gpointer data) {
  auto* portal = static_cast<PortalWindow*>(data);
  if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
    webkit_policy_decision_ignore(decision);
    return TRUE;
  }
  if (type != WEBKIT_POLICY_DECISION_TYPE_RESPONSE) return FALSE;
  auto* response = WEBKIT_RESPONSE_POLICY_DECISION(decision);
  if (!webkit_response_policy_decision_is_main_frame_main_resource(response)) return FALSE;
  auto* message = webkit_response_policy_decision_get_response(response);
  const guint code = webkit_uri_response_get_status_code(message);
  const gchar* uri = webkit_uri_response_get_uri(message);
  if (code == 401 || code == 403 || !can_extract(uri, true)) {
    webkit_policy_decision_ignore(decision);
    finish_background(portal, "signIn");
    return TRUE;
  }
  return FALSE;
}

gboolean background_failed(WebKitWebView*, WebKitLoadEvent, const gchar*, GError*, gpointer data) {
  finish_background(static_cast<PortalWindow*>(data), "failed");
  return TRUE;
}

void auto_homework(PortalWindow* portal, FlMethodCall* call) {
  portal->background_call = FL_METHOD_CALL(g_object_ref(call));
  portal->background_cancel = g_cancellable_new();
  portal->background = gtk_offscreen_window_new();
  auto* view = WEBKIT_WEB_VIEW(webkit_web_view_new());
  portal->background_view = view;
  gtk_window_set_default_size(GTK_WINDOW(portal->background), 960, 720);
  gtk_container_add(GTK_CONTAINER(portal->background), GTK_WIDGET(view));
  g_object_set_data(G_OBJECT(view), "periodify-portal", portal);
  g_signal_connect(view, "decide-policy", G_CALLBACK(background_policy), portal);
  g_signal_connect(view, "load-changed", G_CALLBACK(background_loaded), portal);
  g_signal_connect(view, "load-failed", G_CALLBACK(background_failed), portal);
  portal->background_timeout = g_timeout_add_seconds(54, +[](gpointer data) -> gboolean {
    auto* portal = static_cast<PortalWindow*>(data);
    portal->background_timeout = 0;
    finish_background(portal, "failed");
    return G_SOURCE_REMOVE;
  }, portal);
  gtk_widget_show_all(portal->background);
  webkit_web_view_load_uri(view, kHomework);
}

void script_finished(GObject* object, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  auto* cancellation = G_CANCELLABLE(
      g_object_get_data(G_OBJECT(call), "periodify-portal-cancellation"));
  g_autofree gchar* uri = static_cast<gchar*>(
      g_object_steal_data(G_OBJECT(call), "periodify-portal-uri"));
  g_autoptr(JSCValue) value =
      g_object_get_data(G_OBJECT(call), "periodify-portal-homework")
          ? webkit_web_view_call_async_javascript_function_finish(
                WEBKIT_WEB_VIEW(object), result, nullptr)
          : webkit_web_view_evaluate_javascript_finish(
                WEBKIT_WEB_VIEW(object), result, nullptr);
  if (g_cancellable_is_cancelled(cancellation)) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  g_autofree gchar* source =
      value && jsc_value_is_string(value) ? jsc_value_to_string(value) : nullptr;
  complete(call, uri, source);
}

void respond(GtkDialog* dialog, gint response, PortalWindow* portal) {
  if (response != GTK_RESPONSE_APPLY) {
    gtk_widget_destroy(GTK_WIDGET(dialog));
    return;
  }
  if (!portal->pending) return;
  gtk_dialog_set_response_sensitive(dialog, GTK_RESPONSE_APPLY, FALSE);
  FlMethodCall* call = g_steal_pointer(&portal->pending);
  const gchar* uri = webkit_web_view_get_uri(portal->view);
  if (!can_extract(uri) || webkit_web_view_is_loading(portal->view)) {
    complete(call, uri, nullptr);
    g_object_unref(call);
    return;
  }
  g_clear_object(&portal->cancellation);
  portal->cancellation = g_cancellable_new();
  g_object_set_data_full(G_OBJECT(call), "periodify-portal-cancellation",
                         g_object_ref(portal->cancellation), g_object_unref);
  g_object_set_data_full(G_OBJECT(call), "periodify-portal-uri", g_strdup(uri), g_free);
  if (can_extract(uri, true)) {
    g_object_set_data(G_OBJECT(call), "periodify-portal-homework", GINT_TO_POINTER(1));
    webkit_web_view_call_async_javascript_function(
        portal->view, string_argument(call, "homeworkScript"), -1, nullptr,
        nullptr, nullptr, portal->cancellation, script_finished, call);
  } else {
    webkit_web_view_evaluate_javascript(
        portal->view, string_argument(call, "script"), -1, nullptr,
        nullptr, portal->cancellation, script_finished, call);
  }
}

void destroyed(GtkWidget*, PortalWindow* portal) {
  portal->dialog = nullptr;
  if (portal->cancellation) g_cancellable_cancel(portal->cancellation);
  g_clear_object(&portal->cancellation);
  if (portal->pending) {
    fl_method_call_respond_success(portal->pending, nullptr, nullptr);
    g_clear_object(&portal->pending);
  }
}

gboolean navigation(WebKitWebView* view, WebKitPolicyDecision* decision,
                    WebKitPolicyDecisionType type, gpointer) {
  if (type == WEBKIT_POLICY_DECISION_TYPE_RESPONSE) return FALSE;
  auto* action = webkit_navigation_policy_decision_get_navigation_action(
      WEBKIT_NAVIGATION_POLICY_DECISION(decision));
  auto* request = webkit_navigation_action_get_request(action);
  const gchar* uri = webkit_uri_request_get_uri(request);
  if (!uri || !g_str_has_prefix(uri, "https://")) {
    webkit_policy_decision_ignore(decision);
    return TRUE;
  }
  if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
    webkit_policy_decision_ignore(decision);
    webkit_web_view_load_request(view, request);
    return TRUE;
  }
  return FALSE;
}

void show_origin(WebKitWebView* view, GParamSpec*, GtkLabel* label) {
  const gchar* url = webkit_web_view_get_uri(view);
  g_autoptr(GUri) uri = url ? g_uri_parse(url, G_URI_FLAGS_NONE, nullptr) : nullptr;
  const gchar* host = uri ? g_uri_get_host(uri) : nullptr;
  gtk_label_set_text(label, host ? host : "");
}

void open_window(PortalWindow* portal, bool homework) {
  portal->dialog = gtk_dialog_new_with_buttons(
      "Bromcom · Periodify", portal->parent,
      static_cast<GtkDialogFlags>(GTK_DIALOG_MODAL | GTK_DIALOG_DESTROY_WITH_PARENT),
      "Close", GTK_RESPONSE_CLOSE, "Scrape", GTK_RESPONSE_APPLY, nullptr);
  gtk_window_set_default_size(GTK_WINDOW(portal->dialog), 960, 720);
  g_signal_connect(portal->dialog, "response", G_CALLBACK(respond), portal);
  g_signal_connect(portal->dialog, "destroy", G_CALLBACK(destroyed), portal);

  auto* content = GTK_BOX(gtk_dialog_get_content_area(GTK_DIALOG(portal->dialog)));
  auto* toolbar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
  gtk_container_set_border_width(GTK_CONTAINER(toolbar), 10);
  gtk_box_pack_start(content, toolbar, FALSE, FALSE, 0);
  portal->view = WEBKIT_WEB_VIEW(webkit_web_view_new());
  for (auto name : {"Sign in", "Timetable", "Homework"}) {
    auto* button = gtk_button_new_with_label(name);
    const gchar* uri = g_strcmp0(name, "Sign in") == 0 ? kHome
                       : g_strcmp0(name, "Timetable") == 0 ? kTimetable : kHomework;
    g_object_set_data(G_OBJECT(button), "uri", const_cast<gchar*>(uri));
    g_signal_connect(button, "clicked", G_CALLBACK(+[](GtkButton* button, gpointer data) {
      webkit_web_view_load_uri(WEBKIT_WEB_VIEW(data),
          static_cast<const gchar*>(g_object_get_data(G_OBJECT(button), "uri")));
    }), portal->view);
    gtk_box_pack_start(GTK_BOX(toolbar), button, FALSE, FALSE, 0);
  }
  portal->origin = GTK_LABEL(gtk_label_new(""));
  gtk_label_set_ellipsize(portal->origin, PANGO_ELLIPSIZE_END);
  gtk_box_pack_end(GTK_BOX(toolbar), GTK_WIDGET(portal->origin), TRUE, TRUE, 0);
  portal->instruction = GTK_LABEL(gtk_label_new(""));
  gtk_label_set_line_wrap(portal->instruction, TRUE);
  gtk_box_pack_start(content, GTK_WIDGET(portal->instruction), FALSE, FALSE, 8);
  gtk_box_pack_start(content, GTK_WIDGET(portal->view), TRUE, TRUE, 0);
  g_signal_connect(portal->view, "decide-policy", G_CALLBACK(navigation), nullptr);
  g_signal_connect_object(portal->view, "notify::uri", G_CALLBACK(show_origin),
                          portal->origin, G_CONNECT_DEFAULT);
  webkit_web_view_load_uri(portal->view, homework ? kHomework : kHome);
  gtk_widget_show_all(portal->dialog);
}

void handle(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* portal = static_cast<PortalWindow*>(data);
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "close") == 0) {
    if (portal->dialog) gtk_widget_destroy(portal->dialog);
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (g_strcmp0(method, "autoHomework") == 0 && !portal->background_call) {
    auto_homework(portal, call);
  } else if (g_strcmp0(method, "capture") == 0 && !portal->pending) {
    if (!portal->dialog) {
      open_window(portal, g_strcmp0(string_argument(call, "initialSection"), "Homework") == 0);
    }
    portal->pending = FL_METHOD_CALL(g_object_ref(call));
    gtk_label_set_text(portal->instruction, string_argument(call, "instruction"));
    gtk_dialog_set_response_sensitive(GTK_DIALOG(portal->dialog), GTK_RESPONSE_APPLY, TRUE);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}
}  // namespace

void register_portal_window(FlBinaryMessenger* messenger, GtkWindow* parent) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      messenger, "com.im7ames.periodify/linuxPortal", FL_METHOD_CODEC(codec));
  auto* portal = new PortalWindow{parent};
  fl_method_channel_set_method_call_handler(channel, handle, portal, +[](gpointer data) {
    auto* portal = static_cast<PortalWindow*>(data);
    if (portal->dialog) gtk_widget_destroy(portal->dialog);
    finish_background(portal, "failed");
    delete portal;
  });
  g_object_set_data_full(G_OBJECT(parent), "periodify-portal-channel", channel, g_object_unref);
}
