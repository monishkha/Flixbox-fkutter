package com.flixbox.app;

import android.app.AlertDialog;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.SeekBar;
import android.widget.TextView;
import androidx.annotation.NonNull;
import androidx.annotation.OptIn;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.PlaybackParameters;
import androidx.media3.common.Player;
import androidx.media3.common.TrackGroup;
import androidx.media3.common.TrackSelectionOverride;
import androidx.media3.common.Tracks;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.datasource.okhttp.OkHttpDataSource;
import androidx.media3.exoplayer.DefaultLoadControl;
import androidx.media3.exoplayer.DefaultRenderersFactory;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import androidx.media3.extractor.DefaultExtractorsFactory;
import androidx.media3.ui.AspectRatioFrameLayout;
import androidx.media3.ui.PlayerView;
import java.lang.ref.WeakReference;
import java.security.SecureRandom;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocketFactory;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;
import okhttp3.ConnectionSpec;
import okhttp3.OkHttpClient;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Native Android Media3 ExoPlayer Activity with 1:1 FlixBox/NetMirror controls.
 * Plays MKV, MP4, HLS, DASH directly from upstream CDN with zero FFmpeg proxy,
 * 90s forward cache + 30s back buffer for instant seeking, native multi-audio &
 * subtitle track selection, and Android TV D-pad remote support.
 */
@OptIn(markerClass = UnstableApi.class)
public class FlixBoxPlayerActivity extends AppCompatActivity {

    public static final String EXTRA_TITLE = "title";
    public static final String EXTRA_SUBTITLE = "subtitle";
    public static final String EXTRA_SEASON = "season";
    public static final String EXTRA_EPISODE = "episode";
    public static final String EXTRA_IS_LIVE = "isLive";
    public static final String EXTRA_HAS_NEXT = "hasNext";
    public static final String EXTRA_NEXT_LABEL = "nextLabel";
    public static final String EXTRA_INITIAL_POS_MS = "initialPosMs";
    public static final String EXTRA_ACTIVE_INDEX = "activeIndex";
    public static final String EXTRA_CANDIDATES_JSON = "candidatesJson";

    public static final String RESULT_POSITION_MS = "positionMs";
    public static final String RESULT_DURATION_MS = "durationMs";
    public static final String RESULT_PLAY_NEXT = "playNext";
    public static final String RESULT_COMPLETED = "completed";
    public static final String RESULT_ACTIVE_INDEX = "activeIndex";

    private static WeakReference<FlixBoxPlayerActivity> activeInstance = new WeakReference<>(null);

    private static class SubtitleSpec {
        String url;
        String lang;
    }

    private static class SourceCandidate {
        String url;
        String label;
        String quality;
        Map<String, String> headers = new HashMap<>();
        boolean isHls;
        List<SubtitleSpec> subtitles = new ArrayList<>();
    }

    private final List<SourceCandidate> candidates = new ArrayList<>();
    private int activeIndex = 0;
    private String mediaTitle = "FlixBox";
    private String episodeSubtitle = "";
    private int seasonNum = 0;
    private int episodeNum = 0;
    private boolean isLive = false;
    private boolean hasNext = false;
    private String nextLabel = "Next EP";
    private long pendingSeekMs = 0L;
    private boolean finishedWithNext = false;
    private boolean playbackCompleted = false;

    private ExoPlayer player;
    private PlayerView playerView;
    private OkHttpClient okHttpClient;
    private boolean retriedFallbackForCurrent = false;

    private static final String DEFAULT_USER_AGENT =
            "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36";
    private static final Set<String> FORBIDDEN_HEADERS = new HashSet<>(Arrays.asList(
            "host",
            "content-length",
            "connection",
            "accept-encoding",
            "range",
            "transfer-encoding",
            "upgrade",
            "te",
            "keep-alive",
            "proxy-connection"
    ));

    // NetMirror/FlixBox overlay views
    private FrameLayout controlsOverlay;
    private ProgressBar loadingSpinner;
    private TextView qualityBadgeView;
    private TextView playPauseBtn;
    private TextView bottomPlayPauseBtn;
    private TextView timeTextView;
    private TextView toastTextView;
    private TextView nextEpBtn;
    private SeekBar seekBar;
    private LinearLayout errorBox;
    private TextView errorMsgView;

    private boolean controlsVisible = true;
    private boolean isScrubbing = false;
    private float currentSpeed = 1.0f;
    private int currentFitMode = AspectRatioFrameLayout.RESIZE_MODE_FIT;

    private final Handler uiHandler = new Handler(Looper.getMainLooper());
    private final Runnable hideControlsTask = () -> setControlsVisible(false);
    private final Runnable hideToastTask = () -> {
        if (toastTextView != null) toastTextView.setVisibility(View.GONE);
    };
    private final Runnable progressTick = new Runnable() {
        @Override
        public void run() {
            updateProgressUi();
            uiHandler.postDelayed(this, 400);
        }
    };

    public static void updateLiveCandidates(String json) {
        FlixBoxPlayerActivity inst = activeInstance.get();
        if (inst != null && !inst.isFinishing()) {
            inst.runOnUiThread(() -> inst.mergeCandidatesJson(json));
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        activeInstance = new WeakReference<>(this);

        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        enterImmersiveMode();

        Intent intent = getIntent();
        mediaTitle = intent.getStringExtra(EXTRA_TITLE);
        if (TextUtils.isEmpty(mediaTitle)) mediaTitle = "FlixBox";
        episodeSubtitle = intent.getStringExtra(EXTRA_SUBTITLE);
        if (episodeSubtitle == null) episodeSubtitle = "";
        seasonNum = intent.getIntExtra(EXTRA_SEASON, 0);
        episodeNum = intent.getIntExtra(EXTRA_EPISODE, 0);
        isLive = intent.getBooleanExtra(EXTRA_IS_LIVE, false);
        hasNext = intent.getBooleanExtra(EXTRA_HAS_NEXT, false);
        String nl = intent.getStringExtra(EXTRA_NEXT_LABEL);
        if (!TextUtils.isEmpty(nl)) nextLabel = nl;
        pendingSeekMs = intent.getLongExtra(EXTRA_INITIAL_POS_MS, 0L);
        activeIndex = intent.getIntExtra(EXTRA_ACTIVE_INDEX, 0);

        mergeCandidatesJson(intent.getStringExtra(EXTRA_CANDIDATES_JSON));
        if (activeIndex < 0 || activeIndex >= candidates.size()) {
            activeIndex = 0;
        }

        okHttpClient = buildPermissiveOkHttpClient();

        buildUi();
        openCandidate(activeIndex, pendingSeekMs, true, true);
    }

    private OkHttpClient buildPermissiveOkHttpClient() {
        OkHttpClient.Builder builder = new OkHttpClient.Builder()
                .followRedirects(true)
                .followSslRedirects(true)
                .connectTimeout(12, TimeUnit.SECONDS)
                .readTimeout(25, TimeUnit.SECONDS)
                .writeTimeout(15, TimeUnit.SECONDS)
                .retryOnConnectionFailure(true)
                .connectionSpecs(Arrays.asList(
                        ConnectionSpec.MODERN_TLS,
                        ConnectionSpec.COMPATIBLE_TLS,
                        ConnectionSpec.CLEARTEXT
                ));
        try {
            X509TrustManager trustAllManager = new X509TrustManager() {
                @Override
                public void checkClientTrusted(X509Certificate[] chain, String authType) {}

                @Override
                public void checkServerTrusted(X509Certificate[] chain, String authType) {}

                @Override
                public X509Certificate[] getAcceptedIssuers() {
                    return new X509Certificate[0];
                }
            };
            SSLContext sslContext = SSLContext.getInstance("TLS");
            sslContext.init(null, new TrustManager[]{trustAllManager}, new SecureRandom());
            SSLSocketFactory sslSocketFactory = sslContext.getSocketFactory();
            builder.sslSocketFactory(sslSocketFactory, trustAllManager);
            builder.hostnameVerifier((hostname, session) -> true);
        } catch (Exception ignored) {
            // Fall back to default TLS if platform rejects custom SSLContext
        }
        return builder.build();
    }

    private void enterImmersiveMode() {
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        WindowInsetsControllerCompat controller =
                WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
        if (controller != null) {
            controller.hide(WindowInsetsCompat.Type.systemBars());
            controller.setSystemBarsBehavior(
                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        }
    }

    private int dp(int v) {
        return (int) TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics());
    }

    private GradientDrawable pillBg(int fillColor, int strokeColor, int radiusDp) {
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(fillColor);
        gd.setCornerRadius(dp(radiusDp));
        if (strokeColor != Color.TRANSPARENT) {
            gd.setStroke(dp(1), strokeColor);
        }
        return gd;
    }

    private TextView makeButton(String text, int textSizeSp, int padH, int padV, int bgColor, int strokeColor, int radiusDp) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextColor(Color.WHITE);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, textSizeSp);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setGravity(Gravity.CENTER);
        tv.setPadding(dp(padH), dp(padV), dp(padH), dp(padV));
        tv.setBackground(pillBg(bgColor, strokeColor, radiusDp));
        tv.setFocusable(true);
        tv.setClickable(true);
        return tv;
    }

    private void buildUi() {
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);

        // 1. Native Media3 PlayerView
        playerView = new PlayerView(this);
        playerView.setUseController(false);
        playerView.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        playerView.setBackgroundColor(Color.BLACK);
        playerView.setOnClickListener(v -> toggleControls());
        root.addView(playerView, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 2. Controls Overlay (NetMirror / FlixBox 1:1 layout)
        controlsOverlay = new FrameLayout(this);
        controlsOverlay.setBackgroundColor(0x55000000);
        controlsOverlay.setOnClickListener(v -> toggleControls());

        // Top Bar
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(18), dp(14), dp(18), dp(10));

        TextView backBtn = makeButton("←  Back", 13, 14, 7, 0x80000000, 0x44FFFFFF, 22);
        backBtn.setOnClickListener(v -> finishWithResult(false));
        topBar.addView(backBtn);

        qualityBadgeView = makeButton("Auto HD", 12, 11, 6, 0x80000000, 0x33FFFFFF, 8);
        LinearLayout.LayoutParams qbLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        qbLp.leftMargin = dp(10);
        qualityBadgeView.setLayoutParams(qbLp);
        qualityBadgeView.setOnClickListener(v -> showQualityAndSpeedDialog());
        topBar.addView(qualityBadgeView);

        View topSpacer = new View(this);
        topBar.addView(topSpacer, new LinearLayout.LayoutParams(0, 1, 1f));

        TextView closeBtn = makeButton("✕", 16, 12, 6, 0x00000000, Color.TRANSPARENT, 20);
        closeBtn.setOnClickListener(v -> finishWithResult(false));
        topBar.addView(closeBtn);

        controlsOverlay.addView(topBar, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP));

        // Center Transport Row (-10s | Play/Pause | +10s)
        LinearLayout centerRow = new LinearLayout(this);
        centerRow.setOrientation(LinearLayout.HORIZONTAL);
        centerRow.setGravity(Gravity.CENTER);

        TextView rewindBtn = makeButton("↺ 10s", 14, 16, 12, 0x66000000, 0x44FFFFFF, 28);
        rewindBtn.setOnClickListener(v -> seekRelative(-10_000));
        if (!isLive) centerRow.addView(rewindBtn);

        playPauseBtn = makeButton("❚❚", 22, 22, 14, 0x88000000, 0x66FFFFFF, 36);
        LinearLayout.LayoutParams ppLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        ppLp.leftMargin = dp(32);
        ppLp.rightMargin = dp(32);
        playPauseBtn.setLayoutParams(ppLp);
        playPauseBtn.setOnClickListener(v -> togglePlayPause());
        centerRow.addView(playPauseBtn);

        TextView forwardBtn = makeButton("10s ↻", 14, 16, 12, 0x66000000, 0x44FFFFFF, 28);
        forwardBtn.setOnClickListener(v -> seekRelative(10_000));
        if (!isLive) centerRow.addView(forwardBtn);

        controlsOverlay.addView(centerRow, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER));

        // Bottom Bar (Next EP + Crimson Scrubber + Action Icons)
        LinearLayout bottomWrap = new LinearLayout(this);
        bottomWrap.setOrientation(LinearLayout.VERTICAL);
        bottomWrap.setPadding(dp(18), dp(8), dp(18), dp(14));
        GradientDrawable bottomGrad = new GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{0x00000000, 0xEE000000});
        bottomWrap.setBackground(bottomGrad);

        // Next EP floating pill
        if (hasNext) {
            nextEpBtn = makeButton("⏭  " + nextLabel, 12, 14, 7, 0xF2FFFFFF, Color.TRANSPARENT, 20);
            nextEpBtn.setTextColor(Color.BLACK);
            LinearLayout.LayoutParams nLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            nLp.gravity = Gravity.END;
            nLp.bottomMargin = dp(8);
            nextEpBtn.setLayoutParams(nLp);
            nextEpBtn.setOnClickListener(v -> finishWithResult(true));
            bottomWrap.addView(nextEpBtn);
        }

        // Crimson Scrubber
        if (!isLive) {
            seekBar = new SeekBar(this);
            seekBar.setMax(1000);
            seekBar.getProgressDrawable().setColorFilter(
                    0xFFE50914, android.graphics.PorterDuff.Mode.SRC_IN);
            seekBar.getThumb().setColorFilter(
                    0xFFE50914, android.graphics.PorterDuff.Mode.SRC_IN);
            seekBar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
                @Override
                public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                    if (fromUser && player != null) {
                        long dur = player.getDuration();
                        if (dur > 0) {
                            long previewMs = (dur * progress) / 1000L;
                            timeTextView.setText(formatMs(previewMs) + "  /  " + formatMs(dur));
                        }
                    }
                }

                @Override
                public void onStartTrackingTouch(SeekBar bar) {
                    isScrubbing = true;
                    uiHandler.removeCallbacks(hideControlsTask);
                }

                @Override
                public void onStopTrackingTouch(SeekBar bar) {
                    isScrubbing = false;
                    if (player != null && player.getDuration() > 0) {
                        long targetMs = (player.getDuration() * bar.getProgress()) / 1000L;
                        player.seekTo(targetMs);
                    }
                    scheduleControlsAutoHide();
                }
            });
            bottomWrap.addView(seekBar, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        // Bottom Controls Row
        LinearLayout actionRow = new LinearLayout(this);
        actionRow.setOrientation(LinearLayout.HORIZONTAL);
        actionRow.setGravity(Gravity.CENTER_VERTICAL);
        actionRow.setPadding(0, dp(4), 0, 0);

        bottomPlayPauseBtn = makeButton("❚❚", 14, 10, 6, 0x00000000, Color.TRANSPARENT, 8);
        bottomPlayPauseBtn.setOnClickListener(v -> togglePlayPause());
        actionRow.addView(bottomPlayPauseBtn);

        timeTextView = new TextView(this);
        timeTextView.setText(isLive ? "● LIVE STREAM" : "00:00  /  00:00");
        timeTextView.setTextColor(Color.WHITE);
        timeTextView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        timeTextView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        timeTextView.setPadding(dp(8), 0, dp(12), 0);
        actionRow.addView(timeTextView);

        // S•E badge + Title + green episode name
        if (seasonNum > 0 && episodeNum > 0) {
            TextView seBadge = makeButton("S" + seasonNum + "·E" + episodeNum, 10, 7, 3, Color.WHITE, Color.TRANSPARENT, 4);
            seBadge.setTextColor(Color.BLACK);
            seBadge.setFocusable(false);
            actionRow.addView(seBadge);
        }

        TextView titleView = new TextView(this);
        titleView.setText("  " + mediaTitle);
        titleView.setTextColor(Color.WHITE);
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        titleView.setTypeface(Typeface.DEFAULT_BOLD);
        titleView.setMaxLines(1);
        titleView.setEllipsize(TextUtils.TruncateAt.END);
        actionRow.addView(titleView, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        if (!TextUtils.isEmpty(episodeSubtitle)) {
            TextView epSubView = new TextView(this);
            epSubView.setText(" · " + episodeSubtitle);
            epSubView.setTextColor(0xFF22C55E);
            epSubView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
            epSubView.setTypeface(Typeface.DEFAULT_BOLD);
            epSubView.setMaxLines(1);
            epSubView.setEllipsize(TextUtils.TruncateAt.END);
            actionRow.addView(epSubView);
        }

        // Right Control Buttons: Audio, CC, Quality/Speed, Fit
        TextView audioBtn = makeButton("Audio", 11, 10, 6, 0x26FFFFFF, 0x33FFFFFF, 8);
        audioBtn.setOnClickListener(v -> showAudioTracksDialog());
        actionRow.addView(audioBtn, marginLeft(6));

        TextView ccBtn = makeButton("CC", 11, 10, 6, 0x26FFFFFF, 0x33FFFFFF, 8);
        ccBtn.setOnClickListener(v -> showSubtitleTracksDialog());
        actionRow.addView(ccBtn, marginLeft(6));

        TextView qualBtn = makeButton("⚙ Quality", 11, 10, 6, 0x26FFFFFF, 0x33FFFFFF, 8);
        qualBtn.setOnClickListener(v -> showQualityAndSpeedDialog());
        actionRow.addView(qualBtn, marginLeft(6));

        TextView fitBtn = makeButton("Fit", 11, 10, 6, 0x26FFFFFF, 0x33FFFFFF, 8);
        fitBtn.setOnClickListener(v -> cycleFitMode());
        actionRow.addView(fitBtn, marginLeft(6));

        bottomWrap.addView(actionRow);
        controlsOverlay.addView(bottomWrap, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM));

        root.addView(controlsOverlay, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 3. Loading Spinner
        loadingSpinner = new ProgressBar(this);
        loadingSpinner.setIndeterminate(true);
        loadingSpinner.getIndeterminateDrawable().setColorFilter(
                0xFFE50914, android.graphics.PorterDuff.Mode.SRC_IN);
        root.addView(loadingSpinner, new FrameLayout.LayoutParams(dp(48), dp(48), Gravity.CENTER));

        // 4. Toast Pill
        toastTextView = makeButton("", 12, 16, 8, 0xDD11131C, 0x38FFFFFF, 22);
        toastTextView.setVisibility(View.GONE);
        toastTextView.setFocusable(false);
        FrameLayout.LayoutParams tLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        tLp.topMargin = dp(64);
        root.addView(toastTextView, tLp);

        // 5. Error Box
        errorBox = new LinearLayout(this);
        errorBox.setOrientation(LinearLayout.VERTICAL);
        errorBox.setGravity(Gravity.CENTER);
        errorBox.setPadding(dp(22), dp(20), dp(22), dp(20));
        errorBox.setBackground(pillBg(0xF211131C, 0x38FFFFFF, 16));
        errorBox.setVisibility(View.GONE);

        errorMsgView = new TextView(this);
        errorMsgView.setTextColor(Color.WHITE);
        errorMsgView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        errorMsgView.setGravity(Gravity.CENTER);
        errorBox.addView(errorMsgView);

        LinearLayout errBtns = new LinearLayout(this);
        errBtns.setOrientation(LinearLayout.HORIZONTAL);
        errBtns.setGravity(Gravity.CENTER);
        errBtns.setPadding(0, dp(14), 0, 0);

        TextView retryBtn = makeButton("Retry Stream", 13, 16, 9, 0xFFE50914, Color.TRANSPARENT, 10);
        retryBtn.setOnClickListener(v -> {
            errorBox.setVisibility(View.GONE);
            openCandidate(activeIndex, player != null ? player.getCurrentPosition() : pendingSeekMs);
        });
        errBtns.addView(retryBtn);

        TextView switchBtn = makeButton("Switch Source", 13, 16, 9, 0x28FFFFFF, 0x44FFFFFF, 10);
        switchBtn.setOnClickListener(v -> showQualityAndSpeedDialog());
        errBtns.addView(switchBtn, marginLeft(10));

        errorBox.addView(errBtns);
        root.addView(errorBox, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER));

        setContentView(root);
    }

    private LinearLayout.LayoutParams marginLeft(int dpVal) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.leftMargin = dp(dpVal);
        return lp;
    }

    private void mergeCandidatesJson(String jsonStr) {
        if (TextUtils.isEmpty(jsonStr)) return;
        try {
            JSONArray arr = new JSONArray(jsonStr);
            List<String> existingUrls = new ArrayList<>();
            for (SourceCandidate sc : candidates) existingUrls.add(sc.url);

            for (int i = 0; i < arr.length(); i++) {
                JSONObject obj = arr.optJSONObject(i);
                if (obj == null) continue;
                String url = obj.optString("url", "").trim();
                if (!url.startsWith("http") || existingUrls.contains(url)) continue;

                SourceCandidate sc = new SourceCandidate();
                sc.url = url;
                sc.label = obj.optString("label", obj.optString("quality", "Auto HD"));
                sc.quality = obj.optString("quality", "Auto HD");
                sc.isHls = obj.optBoolean("isHls", url.toLowerCase(Locale.US).contains(".m3u8"));

                JSONObject hdrs = obj.optJSONObject("headers");
                if (hdrs != null) {
                    Iterator<String> keys = hdrs.keys();
                    while (keys.hasNext()) {
                        String k = keys.next();
                        String v = hdrs.optString(k, "").trim();
                        if (!v.isEmpty()) sc.headers.put(k, v);
                    }
                }

                JSONArray subs = obj.optJSONArray("subtitles");
                if (subs != null) {
                    for (int j = 0; j < subs.length(); j++) {
                        JSONObject subObj = subs.optJSONObject(j);
                        if (subObj == null) continue;
                        String sUrl = subObj.optString("url", "").trim();
                        if (sUrl.startsWith("http")) {
                            SubtitleSpec spec = new SubtitleSpec();
                            spec.url = sUrl;
                            spec.lang = subObj.optString("lang", "Subtitles");
                            sc.subtitles.add(spec);
                        }
                    }
                }
                existingUrls.add(url);
                candidates.add(sc);
            }
        } catch (Exception ignored) {
        }
    }

    private void openCandidate(int idx, long resumePositionMs) {
        openCandidate(idx, resumePositionMs, true, true);
    }

    private void openCandidate(
            int idx,
            long resumePositionMs,
            boolean useCustomHeaders,
            boolean allowMimeHint
    ) {
        if (candidates.isEmpty()) {
            showError("No playable stream found.");
            return;
        }
        activeIndex = Math.max(0, Math.min(idx, candidates.size() - 1));
        if (useCustomHeaders && allowMimeHint) {
            retriedFallbackForCurrent = false;
        }
        SourceCandidate cand = candidates.get(activeIndex);
        if (qualityBadgeView != null) {
            qualityBadgeView.setText(isLive ? "LIVE HD" : cand.label);
        }

        releasePlayer();
        loadingSpinner.setVisibility(View.VISIBLE);
        errorBox.setVisibility(View.GONE);

        // Sanitize & deduplicate headers case-insensitively so backend headers never conflict with OkHttp/ExoPlayer
        String resolvedUserAgent = DEFAULT_USER_AGENT;
        Map<String, String> cleanHeaders = new LinkedHashMap<>();
        boolean hasAccept = false;

        if (useCustomHeaders && cand.headers != null) {
            Map<String, String> seenLowerKeys = new HashMap<>();
            for (Map.Entry<String, String> entry : cand.headers.entrySet()) {
                if (entry.getKey() == null || entry.getValue() == null) continue;
                String rawKey = entry.getKey().trim();
                String rawVal = entry.getValue().trim();
                if (rawKey.isEmpty() || rawVal.isEmpty()) continue;
                String lowerKey = rawKey.toLowerCase(Locale.US);
                if (FORBIDDEN_HEADERS.contains(lowerKey)) continue;
                if ("user-agent".equals(lowerKey)) {
                    resolvedUserAgent = rawVal;
                    continue;
                }
                if ("accept".equals(lowerKey)) {
                    hasAccept = true;
                }
                String prevKey = seenLowerKeys.get(lowerKey);
                if (prevKey != null) {
                    cleanHeaders.remove(prevKey);
                }
                seenLowerKeys.put(lowerKey, rawKey);
                cleanHeaders.put(rawKey, rawVal);
            }
        }
        if (!hasAccept) {
            cleanHeaders.put("Accept", "*/*");
        }

        OkHttpDataSource.Factory dataSourceFactory = new OkHttpDataSource.Factory(okHttpClient)
                .setUserAgent(resolvedUserAgent)
                .setDefaultRequestProperties(cleanHeaders);

        // Tuned LoadControl: 500ms instant start + 90s forward cache + 30s back cache = zero seek stutter
        DefaultLoadControl loadControl = new DefaultLoadControl.Builder()
                .setBufferDurationsMs(15_000, 90_000, 500, 1_500)
                .setBackBuffer(30_000, true)
                .build();

        DefaultExtractorsFactory extractorsFactory = new DefaultExtractorsFactory()
                .setConstantBitrateSeekingEnabled(true);

        DefaultRenderersFactory renderersFactory = new DefaultRenderersFactory(this)
                .setEnableDecoderFallback(true)
                .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER);

        player = new ExoPlayer.Builder(this, renderersFactory)
                .setMediaSourceFactory(new DefaultMediaSourceFactory(dataSourceFactory, extractorsFactory))
                .setLoadControl(loadControl)
                .build();

        playerView.setPlayer(player);
        playerView.setResizeMode(currentFitMode);

        MediaItem.Builder itemBuilder = new MediaItem.Builder().setUri(Uri.parse(cand.url));
        if (allowMimeHint) {
            String lowUrl = cand.url.toLowerCase(Locale.US);
            if (cand.isHls || lowUrl.contains(".m3u8") || lowUrl.contains("mpegurl")) {
                itemBuilder.setMimeType(MimeTypes.APPLICATION_M3U8);
            } else if (lowUrl.contains(".mpd")) {
                itemBuilder.setMimeType(MimeTypes.APPLICATION_MPD);
            }
        }

        if (!cand.subtitles.isEmpty()) {
            List<MediaItem.SubtitleConfiguration> subConfigs = new ArrayList<>();
            for (SubtitleSpec spec : cand.subtitles) {
                String mime = spec.url.toLowerCase(Locale.US).contains(".srt")
                        ? MimeTypes.APPLICATION_SUBRIP
                        : MimeTypes.TEXT_VTT;
                subConfigs.add(new MediaItem.SubtitleConfiguration.Builder(Uri.parse(spec.url))
                        .setMimeType(mime)
                        .setLabel(spec.lang)
                        .setLanguage(spec.lang)
                        .build());
            }
            itemBuilder.setSubtitleConfigurations(subConfigs);
        }

        final boolean hadExtraHeadersOrMime =
                (useCustomHeaders && cand.headers != null && !cand.headers.isEmpty()) ||
                (allowMimeHint && cand.isHls);

        player.addListener(new Player.Listener() {
            @Override
            public void onPlaybackStateChanged(int state) {
                if (state == Player.STATE_BUFFERING) {
                    loadingSpinner.setVisibility(View.VISIBLE);
                } else if (state == Player.STATE_READY) {
                    loadingSpinner.setVisibility(View.GONE);
                    scheduleControlsAutoHide();
                } else if (state == Player.STATE_ENDED) {
                    loadingSpinner.setVisibility(View.GONE);
                    playbackCompleted = true;
                    if (hasNext) {
                        finishWithResult(true);
                    } else {
                        setControlsVisible(true);
                    }
                }
            }

            @Override
            public void onIsPlayingChanged(boolean isPlaying) {
                String icon = isPlaying ? "❚❚" : "▶";
                if (playPauseBtn != null) playPauseBtn.setText(icon);
                if (bottomPlayPauseBtn != null) bottomPlayPauseBtn.setText(icon);
                if (isPlaying) scheduleControlsAutoHide();
            }

            @Override
            public void onPlayerError(@NonNull PlaybackException error) {
                long curPos = player != null ? Math.max(0L, player.getCurrentPosition()) : resumePositionMs;
                // Auto-recover if strict headers or forced HLS MIME caused rejection on this direct URL
                if (!retriedFallbackForCurrent && hadExtraHeadersOrMime) {
                    retriedFallbackForCurrent = true;
                    openCandidate(activeIndex, curPos, false, false);
                    return;
                }
                if (activeIndex + 1 < candidates.size()) {
                    showToast("Switching to backup source...");
                    openCandidate(activeIndex + 1, curPos, true, true);
                } else {
                    loadingSpinner.setVisibility(View.GONE);
                    showError("Stream failed to play. Tap Retry or switch source.");
                }
            }
        });

        player.setMediaItem(itemBuilder.build());
        if (resumePositionMs > 4_000L && !isLive) {
            player.seekTo(resumePositionMs);
        }
        player.setPlaybackParameters(new PlaybackParameters(currentSpeed));
        player.prepare();
        player.setPlayWhenReady(true);

        uiHandler.removeCallbacks(progressTick);
        uiHandler.post(progressTick);
    }

    private void showError(String msg) {
        errorMsgView.setText(msg);
        errorBox.setVisibility(View.VISIBLE);
        setControlsVisible(true);
    }

    private void togglePlayPause() {
        if (player == null) return;
        if (player.isPlaying()) {
            player.pause();
            setControlsVisible(true);
        } else {
            player.play();
            scheduleControlsAutoHide();
        }
    }

    private void seekRelative(long deltaMs) {
        if (player == null || isLive) return;
        long dur = player.getDuration();
        long cur = player.getCurrentPosition();
        long next = cur + deltaMs;
        if (next < 0) next = 0;
        if (dur > 0 && next > dur) next = dur;
        player.seekTo(next);
        showToast(deltaMs > 0 ? "+10s" : "-10s");
        setControlsVisible(true);
        scheduleControlsAutoHide();
    }

    private void cycleFitMode() {
        if (currentFitMode == AspectRatioFrameLayout.RESIZE_MODE_FIT) {
            currentFitMode = AspectRatioFrameLayout.RESIZE_MODE_ZOOM;
            showToast("Screen Fit: Zoom");
        } else if (currentFitMode == AspectRatioFrameLayout.RESIZE_MODE_ZOOM) {
            currentFitMode = AspectRatioFrameLayout.RESIZE_MODE_FILL;
            showToast("Screen Fit: Stretch");
        } else {
            currentFitMode = AspectRatioFrameLayout.RESIZE_MODE_FIT;
            showToast("Screen Fit: Original");
        }
        if (playerView != null) {
            playerView.setResizeMode(currentFitMode);
        }
    }

    private void showQualityAndSpeedDialog() {
        uiHandler.removeCallbacks(hideControlsTask);
        List<String> labels = new ArrayList<>();
        for (int i = 0; i < candidates.size(); i++) {
            String prefix = (i == activeIndex) ? "✓  " : "    ";
            labels.add(prefix + candidates.get(i).label);
        }
        final int speedStartIdx = labels.size();
        final float[] speeds = new float[]{0.75f, 1.0f, 1.25f, 1.5f, 2.0f};
        for (float sp : speeds) {
            String prefix = (Math.abs(sp - currentSpeed) < 0.01f) ? "✓  " : "    ";
            labels.add(prefix + "Speed: " + sp + "x");
        }

        new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                .setTitle("Quality & Playback Speed")
                .setItems(labels.toArray(new String[0]), (dialog, which) -> {
                    if (which < speedStartIdx) {
                        if (which != activeIndex) {
                            long pos = player != null ? player.getCurrentPosition() : 0L;
                            showToast("Switching to " + candidates.get(which).label);
                            openCandidate(which, pos);
                        }
                    } else {
                        currentSpeed = speeds[which - speedStartIdx];
                        if (player != null) {
                            player.setPlaybackParameters(new PlaybackParameters(currentSpeed));
                        }
                        showToast("Speed: " + currentSpeed + "x");
                    }
                    scheduleControlsAutoHide();
                })
                .setOnCancelListener(d -> scheduleControlsAutoHide())
                .show();
    }

    private void showAudioTracksDialog() {
        if (player == null) return;
        uiHandler.removeCallbacks(hideControlsTask);

        final List<String> names = new ArrayList<>();
        final List<TrackGroup> groups = new ArrayList<>();
        final List<Integer> trackIndices = new ArrayList<>();

        Tracks tracks = player.getCurrentTracks();
        for (Tracks.Group group : tracks.getGroups()) {
            if (group.getType() != C.TRACK_TYPE_AUDIO) continue;
            for (int i = 0; i < group.length; i++) {
                if (!group.isTrackSupported(i)) continue;
                Format fmt = group.getTrackFormat(i);
                String label = !TextUtils.isEmpty(fmt.label) ? fmt.label
                        : (!TextUtils.isEmpty(fmt.language) ? fmt.language.toUpperCase(Locale.US) : "Audio " + (names.size() + 1));
                String prefix = group.isTrackSelected(i) ? "✓  " : "    ";
                names.add(prefix + label);
                groups.add(group.getMediaTrackGroup());
                trackIndices.add(i);
            }
        }

        if (names.isEmpty()) {
            showToast("Default audio track active");
            scheduleControlsAutoHide();
            return;
        }

        new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                .setTitle("Audio Track")
                .setItems(names.toArray(new String[0]), (dialog, which) -> {
                    TrackSelectionOverride override =
                            new TrackSelectionOverride(groups.get(which), trackIndices.get(which));
                    player.setTrackSelectionParameters(
                            player.getTrackSelectionParameters()
                                    .buildUpon()
                                    .setOverrideForType(override)
                                    .build());
                    showToast("Audio: " + names.get(which).replace("✓", "").trim());
                    scheduleControlsAutoHide();
                })
                .setOnCancelListener(d -> scheduleControlsAutoHide())
                .show();
    }

    private void showSubtitleTracksDialog() {
        if (player == null) return;
        uiHandler.removeCallbacks(hideControlsTask);

        final List<String> names = new ArrayList<>();
        final List<TrackGroup> groups = new ArrayList<>();
        final List<Integer> trackIndices = new ArrayList<>();

        names.add("Off");
        groups.add(null);
        trackIndices.add(-1);

        Tracks tracks = player.getCurrentTracks();
        for (Tracks.Group group : tracks.getGroups()) {
            if (group.getType() != C.TRACK_TYPE_TEXT) continue;
            for (int i = 0; i < group.length; i++) {
                if (!group.isTrackSupported(i)) continue;
                Format fmt = group.getTrackFormat(i);
                String label = !TextUtils.isEmpty(fmt.label) ? fmt.label
                        : (!TextUtils.isEmpty(fmt.language) ? fmt.language.toUpperCase(Locale.US) : "Subtitles " + names.size());
                String prefix = group.isTrackSelected(i) ? "✓  " : "    ";
                names.add(prefix + label);
                groups.add(group.getMediaTrackGroup());
                trackIndices.add(i);
            }
        }

        new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                .setTitle("Subtitles (CC)")
                .setItems(names.toArray(new String[0]), (dialog, which) -> {
                    if (which == 0) {
                        player.setTrackSelectionParameters(
                                player.getTrackSelectionParameters()
                                        .buildUpon()
                                        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                                        .build());
                        showToast("Subtitles Off");
                    } else {
                        TrackSelectionOverride override =
                                new TrackSelectionOverride(groups.get(which), trackIndices.get(which));
                        player.setTrackSelectionParameters(
                                player.getTrackSelectionParameters()
                                        .buildUpon()
                                        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                                        .setOverrideForType(override)
                                        .build());
                        showToast("Subtitles: " + names.get(which).replace("✓", "").trim());
                    }
                    scheduleControlsAutoHide();
                })
                .setOnCancelListener(d -> scheduleControlsAutoHide())
                .show();
    }

    private void updateProgressUi() {
        if (player == null || isLive || isScrubbing) return;
        long pos = Math.max(0L, player.getCurrentPosition());
        long dur = Math.max(0L, player.getDuration());
        long buf = Math.max(0L, player.getBufferedPosition());
        if (dur > 0 && seekBar != null) {
            seekBar.setProgress((int) ((pos * 1000L) / dur));
            seekBar.setSecondaryProgress((int) ((buf * 1000L) / dur));
            timeTextView.setText(formatMs(pos) + "  /  " + formatMs(dur));
        }
    }

    private void toggleControls() {
        setControlsVisible(!controlsVisible);
        if (controlsVisible) scheduleControlsAutoHide();
    }

    private void setControlsVisible(boolean visible) {
        controlsVisible = visible;
        if (controlsOverlay != null) {
            controlsOverlay.setVisibility(visible ? View.VISIBLE : View.INVISIBLE);
        }
        if (visible) enterImmersiveMode();
    }

    private void scheduleControlsAutoHide() {
        uiHandler.removeCallbacks(hideControlsTask);
        if (player != null && player.isPlaying() && !isScrubbing) {
            uiHandler.postDelayed(hideControlsTask, 3500);
        }
    }

    private void showToast(String msg) {
        if (toastTextView == null) return;
        toastTextView.setText(msg);
        toastTextView.setVisibility(View.VISIBLE);
        uiHandler.removeCallbacks(hideToastTask);
        uiHandler.postDelayed(hideToastTask, 1500);
    }

    private String formatMs(long ms) {
        long totalSec = Math.max(0L, ms / 1000L);
        long h = totalSec / 3600L;
        long m = (totalSec % 3600L) / 60L;
        long s = totalSec % 60L;
        if (h > 0) {
            return String.format(Locale.US, "%d:%02d:%02d", h, m, s);
        }
        return String.format(Locale.US, "%02d:%02d", m, s);
    }

    private void finishWithResult(boolean playNext) {
        finishedWithNext = playNext;
        Intent out = new Intent();
        long pos = player != null ? Math.max(0L, player.getCurrentPosition()) : 0L;
        long dur = player != null ? Math.max(0L, player.getDuration()) : 0L;
        out.putExtra(RESULT_POSITION_MS, pos);
        out.putExtra(RESULT_DURATION_MS, dur);
        out.putExtra(RESULT_PLAY_NEXT, finishedWithNext);
        out.putExtra(RESULT_COMPLETED, playbackCompleted);
        out.putExtra(RESULT_ACTIVE_INDEX, activeIndex);
        setResult(RESULT_OK, out);
        finish();
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_DPAD_RIGHT) {
            seekRelative(10_000);
            return true;
        } else if (keyCode == KeyEvent.KEYCODE_DPAD_LEFT) {
            seekRelative(-10_000);
            return true;
        } else if (keyCode == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE || keyCode == KeyEvent.KEYCODE_SPACE) {
            togglePlayPause();
            return true;
        } else if (keyCode == KeyEvent.KEYCODE_DPAD_CENTER || keyCode == KeyEvent.KEYCODE_ENTER) {
            if (!controlsVisible) {
                setControlsVisible(true);
                scheduleControlsAutoHide();
                return true;
            }
        } else if (keyCode == KeyEvent.KEYCODE_BACK) {
            finishWithResult(false);
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    private void releasePlayer() {
        uiHandler.removeCallbacks(progressTick);
        uiHandler.removeCallbacks(hideControlsTask);
        if (player != null) {
            player.release();
            player = null;
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        if (player != null) player.pause();
    }

    @Override
    protected void onDestroy() {
        releasePlayer();
        if (activeInstance.get() == this) {
            activeInstance.clear();
        }
        super.onDestroy();
    }
}
