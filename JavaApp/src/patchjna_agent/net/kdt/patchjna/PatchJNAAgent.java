package net.kdt.patchjna;

import java.io.*;
import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.IllegalClassFormatException;
import java.lang.instrument.Instrumentation;
import java.lang.reflect.InvocationTargetException;
import java.security.ProtectionDomain;

public class PatchJNAAgent implements ClassFileTransformer {
    public byte[] transform(ClassLoader loader, String className, Class<?> classBeingRedefined,
    ProtectionDomain protectionDomain, byte[] classfileBuffer) throws IllegalClassFormatException {
        byte[] transformeredByteCode = classfileBuffer;
        if ("com/mojang/blaze3d/platform/MacosUtil".equals(className)) return notMac(classfileBuffer);
        if ("com/sun/jna/Platform".equals(className)) {
            System.out.println("PatchJNAAgent: Replacing class");
            try {
                InputStream inputStream = PatchJNAAgent.class.getClassLoader().getResourceAsStream("com/sun/jna/Platform.class.patch");
                transformeredByteCode = new byte[inputStream.available()];
                DataInputStream dataInputStream = new DataInputStream(inputStream);
                dataInputStream.readFully(transformeredByteCode);
            } catch (Exception e) {
                e.printStackTrace();
            }
        }
        return transformeredByteCode;
    }

    // The JVM says "Mac OS X", so 26.x looks for the Mac menu bar with a Mac-only library, which iOS refuses.
    // Turns "IS_MACOS = platform == OSX ? true : false" into "? false : false".
    static byte[] notMac(byte[] code) {
        for (int i = 0; i + 5 < code.length; i++) {
            if (code[i] == 4 && code[i + 1] == (byte) 0xa7 && code[i + 2] == 0 && code[i + 3] == 4 && code[i + 4] == 3 && code[i + 5] == (byte) 0xb3) {
                byte[] patched = code.clone();
                patched[i] = 3;
                System.out.println("PatchJNAAgent: MacosUtil off");
                return patched;
            }
        }
        return null;
    }

    public static void premain(String args, Instrumentation instrumentation) {
        System.out.println("PatchJNAAgent: premain called");
        instrumentation.addTransformer(new PatchJNAAgent());
    }
}
