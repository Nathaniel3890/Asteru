package ani.aayush262.dartotsu;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

class NativeTraceTest {
    static byte[] join(byte[]... fields) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        for (byte[] field : fields) out.write(field, 0, field.length);
        return out.toByteArray();
    }

    static byte[] block(int field, byte[] body) {
        if (body.length >= 128) throw new AssertionError();
        return join(new byte[]{(byte)(field * 8 + 2), (byte)body.length}, body);
    }

    static byte[] thread(int id, String file) {
        byte[] path = block(6, file.getBytes(StandardCharsets.UTF_8));
        byte[] entry = join(new byte[]{8, (byte)id}, block(2, block(4, path)));
        return join(new byte[]{(byte)130, 1, (byte)entry.length}, entry);
    }

    static void check(String expected, byte[] input) {
        String result = NativeTrace.describe(new ByteArrayInputStream(input));
        if (!expected.equals(result)) throw new AssertionError(result);
    }

    public static void main(String[] args) {
        byte[] example = join(new byte[]{48, 7},
            block(14, "Scudo ERROR: sensitive content".getBytes(StandardCharsets.UTF_8)),
            thread(6, "libflutter.so"), thread(7, "/private/path/libmpv.so"));
        check("allocator,mpv", example);
        check("gpu", join(thread(9, "libGLES_adreno.so"), new byte[]{48, 9}));
        check("", join(new byte[]{48, 7}, thread(7, "/account/sensitive.so")));
        check("", new byte[]{48, 7, 114, 127});
        check("", new byte[0]);
        for (int n = 0; n < example.length; n++)
            NativeTrace.describe(new ByteArrayInputStream(Arrays.copyOf(example, n)));
        System.out.println("Native trace checks passed");
    }
}
