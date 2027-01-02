package org.lwjgl.openal;

import java.nio.IntBuffer;

/**
 * O OpenAL que vai no app e anterior a esta extensao, mas o Minecraft 26.x pergunta por ela sem olhar
 * antes se existe, e fechava. Com "nao tem", ele confere a saida de som de tempos em tempos, como antes.
 */
public class SOFTSystemEvents {
    public static final int
        ALC_EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT = 0x19D6,
        ALC_EVENT_TYPE_DEVICE_ADDED_SOFT = 0x19D7,
        ALC_EVENT_TYPE_DEVICE_REMOVED_SOFT = 0x19D8,
        ALC_PLAYBACK_DEVICE_SOFT = 0x19D4,
        ALC_CAPTURE_DEVICE_SOFT = 0x19D5,
        ALC_EVENT_SUPPORTED_SOFT = 0x19D9,
        ALC_EVENT_NOT_SUPPORTED_SOFT = 0x19DA;

    protected SOFTSystemEvents() {
        throw new UnsupportedOperationException();
    }

    public static int alcEventIsSupportedSOFT(int eventType, int deviceType) {
        return ALC_EVENT_NOT_SUPPORTED_SOFT;
    }

    public static boolean nalcEventControlSOFT(int count, long events, boolean enable) {
        return false;
    }

    public static boolean alcEventControlSOFT(IntBuffer events, boolean enable) {
        return false;
    }

    public static boolean alcEventControlSOFT(int[] events, boolean enable) {
        return false;
    }

    public static void nalcEventCallbackSOFT(long callback, long userParam) {
    }

    public static void alcEventCallbackSOFT(SOFTSystemEventProcI callback, long userParam) {
    }
}
