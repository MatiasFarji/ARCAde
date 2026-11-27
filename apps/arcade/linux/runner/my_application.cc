#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gdk/gdkwayland.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void browser_launch_finished(GObject*, GAsyncResult* result,
                                    gpointer user_data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(user_data);
  g_autoptr(GError) error = nullptr;
  const gboolean accepted =
      g_app_info_launch_default_for_uri_finish(result, &error);
  g_autoptr(FlValue) launched = fl_value_new_map();
  fl_value_set_string_take(launched, "accepted", fl_value_new_bool(accepted));
  fl_value_set_string_take(
      launched, "activationToken",
      fl_value_new_bool(g_object_get_data(G_OBJECT(call), "activation-token") !=
                        nullptr));
  if (error != nullptr) {
    fl_value_set_string_take(
        launched, "domain", fl_value_new_string(g_quark_to_string(error->domain)));
    fl_value_set_string_take(launched, "code", fl_value_new_int(error->code));
  }
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(launched));
  fl_method_call_respond(call, response, nullptr);
}

static void window_method_call_cb(FlMethodChannel* channel,
                                  FlMethodCall* call,
                                  gpointer user_data) {
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "browserHandler") == 0) {
    g_autoptr(GAppInfo) handler =
        g_app_info_get_default_for_uri_scheme("https");
    const gchar* id = handler == nullptr ? nullptr : g_app_info_get_id(handler);
    g_autoptr(FlValue) result = id == nullptr ? fl_value_new_null()
                                           : fl_value_new_string(id);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "openBrowser") == 0) {
    FlValue* arguments = fl_method_call_get_args(call);
    const gchar* uri =
        arguments != nullptr &&
                fl_value_get_type(arguments) == FL_VALUE_TYPE_STRING
            ? fl_value_get_string(arguments)
            : nullptr;
    // The external browser needs no exported Wayland parent window.
    if (uri != nullptr && g_str_has_prefix(uri, "https://")) {
      GtkWidget* window = GTK_WIDGET(user_data);
      GdkDisplay* display = gtk_widget_get_display(window);
      g_autoptr(GdkAppLaunchContext) context =
          gdk_display_get_app_launch_context(display);
      gdk_app_launch_context_set_screen(context, gtk_widget_get_screen(window));
      gdk_app_launch_context_set_timestamp(context, gtk_get_current_event_time());
      // Older GIO exports the notification ID only as DESKTOP_STARTUP_ID.
      // Chromium forwards XDG_ACTIVATION_TOKEN to its running instance.
      if (GDK_IS_WAYLAND_DISPLAY(display)) {
        g_autoptr(GAppInfo) browser =
            g_app_info_get_default_for_uri_scheme("https");
        if (browser != nullptr) {
          g_autofree gchar* token = g_app_launch_context_get_startup_notify_id(
              G_APP_LAUNCH_CONTEXT(context), browser, nullptr);
          if (token != nullptr && *token != '\0') {
            g_app_launch_context_setenv(G_APP_LAUNCH_CONTEXT(context),
                                        "XDG_ACTIVATION_TOKEN", token);
            g_object_set_data(G_OBJECT(call), "activation-token",
                              GINT_TO_POINTER(1));
          }
        }
      }
      g_app_info_launch_default_for_uri_async(
          uri, G_APP_LAUNCH_CONTEXT(context), nullptr, browser_launch_finished,
          g_object_ref(call));
      return;
    }
    response = FL_METHOD_RESPONSE(fl_method_error_response_new(
        "invalid-uri", "Expected an HTTPS URI.", nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* active =
      gtk_application_get_active_window(GTK_APPLICATION(application));
  if (active != nullptr) {
    gtk_window_present_with_time(active, GDK_CURRENT_TIME);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "ARCAde");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "arcade/window",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(window_channel,
                                            window_method_call_cb, window,
                                            nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, nullptr));
}
