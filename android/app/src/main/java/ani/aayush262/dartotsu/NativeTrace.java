package ani.aayush262.dartotsu;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Set;

/**
 * Best-effort subset of AOSP debuggerd/proto/tombstone.proto. Return only
 * fixed labels for the crashing thread. No registers, addresses, messages,
 * thread names, paths or log text leave this reader.
 */
public final class NativeTrace {
    private static final int LIMIT = 1024 * 1024;
    private final byte[] bytes;
    private int pos;
    private final int end;

    private NativeTrace(byte[] bytes, int pos, int end) {
        this.bytes = bytes;
        this.pos = pos;
        this.end = end;
    }

    public static String describe(InputStream stream) {
        if (stream == null) return "";
        try {
            byte[] buf = new byte[LIMIT];
            int n = 0;
            while (n < buf.length) {
                int count = stream.read(buf, n, buf.length - n);
                if (count <= 0) break;
                n += count;
            }
            return new NativeTrace(buf, 0, n).summary();
        } catch (IOException | RuntimeException ignored) {
            return "";
        }
    }

    private String summary() throws IOException {
        long tid = 0;
        Set<String> labels = new LinkedHashSet<>();
        // First read the tid, then match map entries independent of wire order.
        while (pos < end) {
            int tag = (int) number();
            if (tag == 48) {
                tid = number();
                break;
            }
            skip(tag);
        }
        if (tid <= 0) return "";
        pos = 0;
        while (pos < end && labels.size() < 4) {
            int tag = (int) number();
            if (tag == 114) {
                String message = block().text(2048).toLowerCase(Locale.ROOT);
                if (message.contains("out of memory") || message.contains("bad_alloc")
                        || message.contains("failed to allocate")) labels.add("allocation");
                else if (message.contains("scudo") || message.contains("double free")
                        || message.contains("corrupted heap")) labels.add("allocator");
                else if (message.contains("assertion")) labels.add("assertion");
            } else if (tag == 130) {
                NativeTrace entry = block();
                long key = 0;
                NativeTrace thread = null;
                while (entry.pos < entry.end) {
                    int field = (int) entry.number();
                    if (field == 8) key = entry.number();
                    else if (field == 18) thread = entry.block();
                    else entry.skip(field);
                }
                if (key == tid && thread != null) {
                    thread.frames(labels);
                    break;
                }
            } else skip(tag);
        }
        StringBuilder result = new StringBuilder();
        for (String label : labels) {
            if (result.length() != 0) result.append(',');
            result.append(label);
        }
        return result.toString();
    }

    private void frames(Set<String> labels) throws IOException {
        int count = 0;
        while (pos < end && count < 32 && labels.size() < 4) {
            int tag = (int) number();
            if (tag != 34) { skip(tag); continue; }
            NativeTrace frame = block();
            count++;
            while (frame.pos < frame.end) {
                int field = (int) frame.number();
                if (field != 50) { frame.skip(field); continue; }
                String path = frame.block().text(1024).toLowerCase(Locale.ROOT);
                String name = path.substring(path.lastIndexOf('/') + 1);
                if (name.startsWith("libmpv")) labels.add("mpv");
                else if (name.startsWith("libav") || name.startsWith("libffmpeg"))
                    labels.add("ffmpeg");
                else if (name.equals("libflutter.so")) labels.add("flutter");
                else if (name.equals("libapp.so")) labels.add("dart");
                else if (name.startsWith("libmediandk") || name.startsWith("libstagefright")
                        || name.contains("codec2")) labels.add("codec");
                else if (name.contains("adreno") || name.contains("vulkan")
                        || name.startsWith("libegl") || name.startsWith("libgles")
                        || name.contains("mali.so")) labels.add("gpu");
                else if (name.startsWith("libart.")) labels.add("art");
                else if (name.startsWith("libass.")) labels.add("subtitles");
                else if (name.startsWith("librhttp")) labels.add("network");
                else if (name.startsWith("libsqlite")) labels.add("sqlite");
                break;
            }
        }
    }

    private String text(int limit) {
        return new String(bytes, pos, Math.min(end - pos, limit), StandardCharsets.UTF_8);
    }

    private long number() throws IOException {
        long n = 0;
        for (int shift = 0; shift < 64 && pos < end; shift += 7) {
            int b = bytes[pos++] & 255;
            n |= ((long) (b & 127)) << shift;
            if (b < 128) return n;
        }
        throw new IOException();
    }

    private void advance(long length) throws IOException {
        if (length < 0 || length > end - pos) throw new IOException();
        pos += (int) length;
    }

    private NativeTrace block() throws IOException {
        long length = number();
        int start = pos;
        advance(length);
        return new NativeTrace(bytes, start, pos);
    }

    private void skip(int tag) throws IOException {
        switch (tag & 7) {
            case 0: number(); break;
            case 1: advance(8); break;
            case 2: advance(number()); break;
            case 5: advance(4); break;
            default: throw new IOException();
        }
    }
}
