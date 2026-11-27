# Report keyring failures without unwinding native code.
set(storage_plugin_dir
  "${FLUTTER_MANAGED_DIR}/ephemeral/.plugin_symlinks/flutter_secure_storage_linux/linux")
set(storage_build_dir "${CMAKE_CURRENT_BINARY_DIR}/secure_storage")
set(storage_header "${storage_plugin_dir}/include/Secret.hpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${storage_header}")
file(READ "${storage_header}" storage_source)
set(storage_parse "value = nlohmann::json::parse(result);")
string(FIND "${storage_source}" "${storage_parse}" storage_parse_offset)
if(storage_parse_offset EQUAL -1)
  message(FATAL_ERROR "Revisar el manejo de JSON del plugin de almacenamiento seguro de Linux.")
endif()
string(REPLACE "${storage_parse}" [=[
value = nlohmann::json::parse(result, nullptr, false);
      const bool valid = value.is_object() &&
          std::all_of(value.begin(), value.end(),
                      [](const nlohmann::json &item) { return item.is_string(); });
      if (!valid) {
        lastError.reset(new LibsecretError(
            "InvalidKeyringData", "Secure storage contains an invalid JSON object."));
        return nlohmann::json::object();
      }
]=] storage_source "${storage_source}")
string(PREPEND storage_source "#include <algorithm>\n")
string(REPLACE "class SecretStorage {"
  [=[inline bool arcadeKeyringTrace() {
  return g_strcmp0(g_getenv("ARCADE_KEYRING_TRACE"), "1") == 0;
}

class SecretStorage {]=] storage_source "${storage_source}")
string(REPLACE "    const std::string output = value.dump();"
  [=[    const std::string output = value.dump();
    if (arcadeKeyringTrace())
      g_printerr("ARCAde llavero: escritura JSON exterior, %zu bytes, %zu entradas\n",
                 output.size(), value.size());]=] storage_source "${storage_source}")
# SecretSchema retains the name pointer after the display label changes.
string(REPLACE "  SecretSchema the_schema;"
  "  const std::string schema_name;\n  SecretSchema the_schema;"
  storage_source "${storage_source}")
string(REPLACE ": label(_label) {" ": label(_label), schema_name(_label) {"
  storage_source "${storage_source}")
string(REPLACE "the_schema = {label.c_str()" "the_schema = {schema_name.c_str()"
  storage_source "${storage_source}")
string(REPLACE "  const char *getLabel()"
  "  std::unique_ptr<LibsecretError> lastError;\n  const char *getLabel()"
  storage_source "${storage_source}")
string(REPLACE "    return result;\n  }\n\n  nlohmann::json readFromKeyring()"
  "    if (arcadeKeyringTrace()) g_printerr(\"ARCAde llavero: escritura nativa resultado=%d\\n\", result);\n    if (!result) lastError.reset(new LibsecretError(\"KeyringWriteFailed\", \"Secret Service did not confirm the write.\"));\n    return result;\n  }\n\n  nlohmann::json readFromKeyring()"
  storage_source "${storage_source}")
string(REPLACE "    root[key] = value;"
  "    if (lastError) return false;\n    root[key] = value;"
  storage_source "${storage_source}")
string(REPLACE [=[throw LibsecretError("secret_password_lookupv_sync", err);]=]
  [=[lastError.reset(new LibsecretError("secret_password_lookupv_sync", err)); return value;]=]
  storage_source "${storage_source}")
# Prefer the collection used by store; a global lookup can return an older copy.
string(REPLACE [=[secret_autofree gchar *result = secret_password_lookupv_sync(
        &the_schema, m_attributes.getGHashTable(), nullptr, &err)]=]
  [=[g_autofree gchar *result = lookupPassword(&err);
    if (arcadeKeyringTrace())
      g_printerr("ARCAde llavero: lectura JSON exterior presente=%d, %zu bytes, error=%d\n",
                 result != nullptr, result ? std::strlen(result) : size_t{0}, err != nullptr)]=]
  storage_source "${storage_source}")
string(REPLACE "private:\n  // Ensures the default keyring"
  [=[private:
  gchar *lookupPassword(GError **error) {
    if (!shouldSkipKeyringWarmup()) {
      g_autoptr(SecretService) service =
          secret_service_get_sync(SECRET_SERVICE_OPEN_SESSION, nullptr, error);
      if (!service) return nullptr;
      g_autoptr(SecretCollection) collection = secret_collection_for_alias_sync(
          service, SECRET_COLLECTION_DEFAULT, SECRET_COLLECTION_NONE, nullptr, error);
      if (*error) return nullptr;
      if (collection) {
        GList *items = secret_collection_search_sync(
            collection, &the_schema, m_attributes.getGHashTable(),
            SECRET_SEARCH_LOAD_SECRETS, nullptr, error);
        if (arcadeKeyringTrace())
          g_printerr("ARCAde llavero: búsqueda local encontrada=%d, error=%d\n",
                     items != nullptr, *error != nullptr);
        gchar *password = nullptr;
        if (items) {
          SecretValue *secret = secret_item_get_secret(SECRET_ITEM(items->data));
          if (secret) {
            gsize bytes = 0;
            secret_value_get(secret, &bytes);
            if (arcadeKeyringTrace())
              g_printerr("ARCAde llavero: Secret Service devolvió %zu bytes crudos\n", bytes);
            password = g_strdup(secret_value_get_text(secret));
            secret_value_unref(secret);
          }
          g_list_free_full(items, g_object_unref);
          return password;
        }
        if (*error) return nullptr;
      }
    }
    if (arcadeKeyringTrace()) g_printerr("ARCAde llavero: búsqueda global\n");
    secret_autofree gchar *password = secret_password_lookupv_sync(
        &the_schema, m_attributes.getGHashTable(), nullptr, error);
    return g_strdup(password);
  }

  // Ensures the default keyring]=] storage_source "${storage_source}")
string(REGEX REPLACE "throw LibsecretError\\(([^\n]+)\\);"
  "lastError.reset(new LibsecretError(\\1)); return false;"
  storage_source "${storage_source}")
file(MAKE_DIRECTORY "${storage_build_dir}/include")
file(WRITE "${storage_build_dir}/include/Secret.hpp" "${storage_source}")
set(storage_plugin_source "${storage_plugin_dir}/flutter_secure_storage_linux_plugin.cc")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${storage_plugin_source}")
file(READ "${storage_plugin_source}" storage_plugin_code)
string(REPLACE "APPLICATION_ID" "\"${ARCADE_STORAGE_ID}\""
  storage_plugin_code "${storage_plugin_code}")
string(REPLACE "  g_autoptr(FlMethodResponse) response = nullptr;"
  "  keyring.lastError.reset();\n  g_autoptr(FlMethodResponse) response = nullptr;"
  storage_plugin_code "${storage_plugin_code}")
string(REPLACE "    fl_method_call_respond(method_call, response, nullptr);" [=[
    if (keyring.lastError) {
      g_autofree gchar *message = g_utf8_make_valid(keyring.lastError->what(), -1);
      g_clear_object(&response);
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          keyring.lastError->code(), message, nullptr));
    }
    fl_method_call_respond(method_call, response, nullptr);
]=] storage_plugin_code "${storage_plugin_code}")
file(WRITE "${storage_build_dir}/flutter_secure_storage_linux_plugin.cc"
  "${storage_plugin_code}")
set_property(TARGET flutter_secure_storage_linux_plugin PROPERTY SOURCES
  "${storage_build_dir}/flutter_secure_storage_linux_plugin.cc")
target_include_directories(flutter_secure_storage_linux_plugin PRIVATE
  "${storage_plugin_dir}" "${storage_plugin_dir}/include")
