package com.flixbox.app;

import android.app.Activity;
import android.content.Intent;
import androidx.activity.result.ActivityResult;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.ActivityCallback;
import com.getcapacitor.annotation.CapacitorPlugin;

@CapacitorPlugin(name = "FlixBoxPlayer")
public class FlixBoxPlayerPlugin extends Plugin {

    @PluginMethod
    public void play(PluginCall call) {
        JSArray candidates = call.getArray("candidates");
        if (candidates == null || candidates.length() == 0) {
            call.reject("No playback candidates provided");
            return;
        }

        Intent intent = new Intent(getContext(), FlixBoxPlayerActivity.class);
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_TITLE, call.getString("title", "FlixBox"));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_SUBTITLE, call.getString("subtitle", ""));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_SEASON, call.getInt("season", 0));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_EPISODE, call.getInt("episode", 0));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_IS_LIVE, call.getBoolean("isLive", false));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_HAS_NEXT, call.getBoolean("hasNextEpisode", false));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_NEXT_LABEL, call.getString("nextEpisodeLabel", "Next EP"));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_INITIAL_POS_MS, call.getLong("initialPositionMs", 0L));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_ACTIVE_INDEX, call.getInt("activeIndex", 0));
        intent.putExtra(FlixBoxPlayerActivity.EXTRA_CANDIDATES_JSON, candidates.toString());

        startActivityForResult(call, intent, "onPlayerResult");
    }

    @PluginMethod
    public void updateCandidates(PluginCall call) {
        JSArray candidates = call.getArray("candidates");
        if (candidates != null && candidates.length() > 0) {
            FlixBoxPlayerActivity.updateLiveCandidates(candidates.toString());
        }
        call.resolve();
    }

    @ActivityCallback
    private void onPlayerResult(PluginCall call, ActivityResult result) {
        if (call == null) {
            return;
        }
        JSObject ret = new JSObject();
        Intent data = result.getData();
        if (result.getResultCode() == Activity.RESULT_OK && data != null) {
            ret.put("positionMs", data.getLongExtra(FlixBoxPlayerActivity.RESULT_POSITION_MS, 0L));
            ret.put("durationMs", data.getLongExtra(FlixBoxPlayerActivity.RESULT_DURATION_MS, 0L));
            ret.put("playNext", data.getBooleanExtra(FlixBoxPlayerActivity.RESULT_PLAY_NEXT, false));
            ret.put("completed", data.getBooleanExtra(FlixBoxPlayerActivity.RESULT_COMPLETED, false));
            ret.put("activeIndex", data.getIntExtra(FlixBoxPlayerActivity.RESULT_ACTIVE_INDEX, 0));
        } else {
            ret.put("positionMs", 0L);
            ret.put("durationMs", 0L);
            ret.put("playNext", false);
            ret.put("completed", false);
        }
        call.resolve(ret);
    }
}
