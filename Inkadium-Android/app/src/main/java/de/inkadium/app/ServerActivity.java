package de.inkadium.app;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.text.InputType;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

/** Chooses another server, for schools that run their own. */
public class ServerActivity extends Activity {
    private TextView note;
    private EditText address;
    private Button save;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        int gap = Math.round(20 * getResources().getDisplayMetrics().density);
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(gap, gap, gap, gap);
        TextView title = new TextView(this);
        title.setText(R.string.server);
        title.setTextSize(20);
        address = new EditText(this);
        address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        address.setSingleLine();
        address.setText(StartActivity.server(this));
        address.setContentDescription(getString(R.string.server));
        note = new TextView(this);
        note.setText(R.string.server_hinweis);
        note.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        save = new Button(this);
        save.setText(R.string.sichern);
        save.setOnClickListener(v -> check());
        for (View v : new View[] {title, address, note, save}) box.addView(v);
        setContentView(box);
    }

    /** "schule.de/app/" becomes "https://schule.de". Null if it is no secure address. */
    static String origin(String text) {
        String t = text.trim();
        Uri u = Uri.parse(t.contains("://") ? t : "https://" + t);
        String host = u.getHost();
        if (!"https".equalsIgnoreCase(u.getScheme()) || host == null || !host.matches("[A-Za-z0-9.-]+") || u.getUserInfo() != null) return null;
        return "https://" + host.toLowerCase(java.util.Locale.ROOT) + (u.getPort() > 0 && u.getPort() != 443 ? ":" + u.getPort() : "");
    }

    private void check() {
        String origin = origin(address.getText().toString());
        if (origin == null) {
            note.setText(R.string.server_ungueltig);
            return;
        }
        save.setEnabled(false);
        note.setText(R.string.server_pruefung);
        new Thread(() -> {
            boolean ok = isInkadium(origin);
            runOnUiThread(() -> {
                if (isDestroyed()) return;
                save.setEnabled(true);
                if (!ok) {
                    note.setText(R.string.server_fehlt);
                    return;
                }
                getSharedPreferences(StartActivity.STORE, MODE_PRIVATE).edit().putString(StartActivity.SERVER, origin).apply();
                startActivity(new Intent(this, StartActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
                finish();
            });
        }).start();
    }

    private static boolean isInkadium(String origin) {
        try {
            HttpURLConnection c = (HttpURLConnection) new URL(origin + "/app/manifest.webmanifest").openConnection();
            c.setConnectTimeout(8000);
            c.setReadTimeout(8000);
            try (InputStream in = c.getInputStream()) {
                byte[] start = new byte[4096];
                int size = 0;
                for (int n; size < start.length && (n = in.read(start, size, start.length - size)) > 0; ) size += n;
                return new String(start, 0, size, StandardCharsets.UTF_8).contains("\"Inkadium\"");
            } finally {
                c.disconnect();
            }
        } catch (Exception e) {
            return false;
        }
    }
}
