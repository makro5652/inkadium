package de.inkadium.app;

import android.content.Context;
import android.net.Uri;
import com.google.androidbrowserhelper.trusted.LauncherActivity;

/** Opens the web app of the chosen server without an address bar. */
public class StartActivity extends LauncherActivity {
    static final String STORE = "inkadium", SERVER = "server";

    static String server(Context c) {
        return c.getSharedPreferences(STORE, MODE_PRIVATE).getString(SERVER, c.getString(R.string.server_url));
    }

    @Override
    protected Uri getLaunchingUrl() {
        // Other apps can start this activity too, so only the known targets count.
        String target = getIntent().getStringExtra("ziel");
        String path = "notiz".equals(target) ? "/app/#notiz" : "kurse".equals(target) ? "/" : "/app/";
        return Uri.parse(server(this) + path);
    }
}
