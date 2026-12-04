#pragma once

#include <gio/gio.h>
#include <memory>
#include <string>

// Listen for AT-SPI focus changes. The only property we query is the accessible role.
class PasswordFocus {
public:
    void start() {
        GDBusConnection* session = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
        if (!session) return;
        GVariant* address = g_dbus_connection_call_sync(session, "org.a11y.Bus", "/org/a11y/bus",
            "org.a11y.Bus", "GetAddress", nullptr, G_VARIANT_TYPE("(s)"), G_DBUS_CALL_FLAGS_NONE,
            500, nullptr, nullptr);
        g_object_unref(session);
        if (!address) return;
        const char* busAddress = nullptr;
        g_variant_get(address, "(&s)", &busAddress);
        bus_ = g_dbus_connection_new_for_address_sync(busAddress,
            (GDBusConnectionFlags)(G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT |
                                   G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION),
            nullptr, nullptr, nullptr);
        g_variant_unref(address);
        if (!bus_) return;

        focusSub_ = g_dbus_connection_signal_subscribe(bus_, nullptr, "org.a11y.atspi.Event.Object",
            "StateChanged", nullptr, "focused", G_DBUS_SIGNAL_FLAGS_NONE, onEvent, this, nullptr);
        windowSub_ = g_dbus_connection_signal_subscribe(bus_, nullptr, "org.a11y.atspi.Event.Window",
            "Deactivate", nullptr, nullptr, G_DBUS_SIGNAL_FLAGS_NONE, onEvent, this, nullptr);
        ownerSub_ = g_dbus_connection_signal_subscribe(bus_, "org.freedesktop.DBus", "org.freedesktop.DBus",
            "NameOwnerChanged", "/org/freedesktop/DBus", nullptr, G_DBUS_SIGNAL_FLAGS_NONE, onOwnerChanged, this, nullptr);
        registerEvent("object:state-changed:focused");
        registerEvent("window:deactivate");
    }

    ~PasswordFocus() {
        *alive_ = false;
        g_cancellable_cancel(cancel_);
        g_object_unref(cancel_);
        if (!bus_) return;
        g_dbus_connection_signal_unsubscribe(bus_, focusSub_);
        g_dbus_connection_signal_unsubscribe(bus_, windowSub_);
        g_dbus_connection_signal_unsubscribe(bus_, ownerSub_);
        g_dbus_connection_close_sync(bus_, nullptr, nullptr);
        g_object_unref(bus_);
    }

    bool isPassword() const { return password_ && bus_ && !g_dbus_connection_is_closed(bus_); }
    bool suppressKeyVisuals() const { return (pending_ || password_) && bus_ && !g_dbus_connection_is_closed(bus_); }

private:
    struct RoleRequest {
        PasswordFocus* monitor;
        unsigned generation;
        std::shared_ptr<bool> alive;
    };
    GCancellable* cancel_ = g_cancellable_new();
    std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
    GDBusConnection* bus_ = nullptr;
    guint focusSub_ = 0, windowSub_ = 0, ownerSub_ = 0;
    std::string sender_;
    std::string path_;
    unsigned generation_ = 0;
    bool password_ = false;
    bool pending_ = false;

    void registerEvent(const char* event) {
        GVariant* reply = g_dbus_connection_call_sync(bus_, "org.a11y.atspi.Registry", "/org/a11y/atspi/registry",
            "org.a11y.atspi.Registry", "RegisterEvent", g_variant_new("(s@ass)", event, g_variant_new_strv(nullptr, 0), ""),
            G_VARIANT_TYPE_UNIT, G_DBUS_CALL_FLAGS_NONE, 350, nullptr, nullptr);
        if (!reply) reply = g_dbus_connection_call_sync(bus_, "org.a11y.atspi.Registry", "/org/a11y/atspi/registry",
            "org.a11y.atspi.Registry", "RegisterEvent", g_variant_new("(s)", event),
            G_VARIANT_TYPE_UNIT, G_DBUS_CALL_FLAGS_NONE, 350, nullptr, nullptr);
        if (reply) g_variant_unref(reply);
    }

    void clear() {
        ++generation_;
        sender_.clear();
        path_.clear();
        pending_ = password_ = false;
    }

    static void onOwnerChanged(GDBusConnection*, const char*, const char*, const char*, const char*,
                               GVariant* args, gpointer data) {
        auto& self = *static_cast<PasswordFocus*>(data);
        if (self.sender_.empty() || !args || !g_variant_is_of_type(args, G_VARIANT_TYPE("(sss)"))) return;
        const char *name = nullptr, *oldOwner = nullptr, *newOwner = nullptr;
        g_variant_get(args, "(&s&s&s)", &name, &oldOwner, &newOwner);
        if (name && newOwner && !*newOwner && self.sender_ == name) self.clear();
    }

    static void onEvent(GDBusConnection* bus, const char* sender, const char* path, const char*,
                        const char* signal, GVariant* args, gpointer data) {
        auto& self = *static_cast<PasswordFocus*>(data);
        if (!sender || !path || !signal || !args) return;
        if (g_str_equal(signal, "Deactivate")) {
            if (self.sender_ == sender) self.clear();
            return;
        }
        if (!g_variant_is_container(args) || g_variant_n_children(args) < 2) return;
        GVariant* child = g_variant_get_child_value(args, 1);
        if (!child) return;
        const bool isInt = g_variant_is_of_type(child, G_VARIANT_TYPE_INT32);
        const gint32 gained = isInt ? g_variant_get_int32(child) : 0;
        g_variant_unref(child);
        if (!isInt) return;
        if (!gained) {
            if (self.sender_ == sender && self.path_ == path) self.clear();
            return;
        }

        self.sender_ = sender;
        self.path_ = path;
        self.pending_ = true;
        const unsigned generation = ++self.generation_;
        g_dbus_connection_call(bus, sender, path, "org.a11y.atspi.Accessible", "GetRole", nullptr,
            G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 300, self.cancel_, onRole,
            new RoleRequest{&self, generation, self.alive_});
    }

    static void onRole(GObject* connection, GAsyncResult* result, gpointer data) {
        std::unique_ptr<RoleRequest> request(static_cast<RoleRequest*>(data));
        GVariant* reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(connection), result, nullptr);
        guint32 role = 0;
        if (reply) {
            g_variant_get(reply, "(u)", &role);
            g_variant_unref(reply);
        }
        if (!*request->alive) return;
        auto& self = *request->monitor;
        if (request->generation != self.generation_) return;
        constexpr guint32 passwordTextRole = 40; // ATSPI_ROLE_PASSWORD_TEXT
        self.password_ = role == passwordTextRole;
        self.pending_ = false;
    }
};
