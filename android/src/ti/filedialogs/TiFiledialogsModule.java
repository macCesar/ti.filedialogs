package ti.filedialogs;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;

import org.appcelerator.kroll.KrollDict;
import org.appcelerator.kroll.KrollFunction;
import org.appcelerator.kroll.KrollModule;
import org.appcelerator.kroll.annotations.Kroll;
import org.appcelerator.titanium.TiApplication;
import org.appcelerator.titanium.util.TiActivityResultHandler;
import org.appcelerator.titanium.util.TiActivitySupport;

import java.io.*;
import java.util.*;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;

@Kroll.module(name="TiFiledialogs", id="ti.filedialogs")
public class TiFiledialogsModule extends KrollModule {
    private final AtomicBoolean busy = new AtomicBoolean();
    private final Executor io = Executors.newSingleThreadExecutor();
    private volatile Uri folder;

    @Kroll.method public void pickFolder(Object options, @Kroll.argument(optional=true) KrollFunction callback) { start("folder", options, callback); }
    @Kroll.method public void pickFile(Object options, @Kroll.argument(optional=true) KrollFunction callback) { start("file", options, callback); }
    @Kroll.method public void pickFiles(Object options, @Kroll.argument(optional=true) KrollFunction callback) { start("files", options, callback); }
    @Kroll.method public void openDocument(Object options, @Kroll.argument(optional=true) KrollFunction callback) { start("document", options, callback); }
    @Kroll.method public void openDocuments(Object options, @Kroll.argument(optional=true) KrollFunction callback) { start("documents", options, callback); }
    @Kroll.method public void saveFile(Object options, @Kroll.argument(optional=true) KrollFunction callback) { start("save", options, callback); }
    @Kroll.method public void listFolder(Object options, @Kroll.argument(optional=true) KrollFunction callback) { start("list", options, callback); }

    private void start(String kind, Object options, KrollFunction callback) {
        if (callback == null && options instanceof KrollFunction) {
            callback = (KrollFunction) options;
            options = null;
        }
        if (callback == null) throw new IllegalArgumentException("A callback is required");
        Request request = new Request(kind, callback);
        if (!busy.compareAndSet(false, true)) {
            request.reply("ERR_BUSY");
            return;
        }
        if (options != null && !(options instanceof Map)) {
            request.finish("ERR_INVALID_OPTIONS");
            return;
        }
        Activity activity = TiApplication.getInstance().getCurrentActivity();
        if (!(activity instanceof TiActivitySupport) || activity.isFinishing()) {
            request.finish("ERR_UNAVAILABLE");
            return;
        }
        Map<?, ?> settings = options == null ? Collections.emptyMap() : (Map<?, ?>) options;
        activity.runOnUiThread(() -> request.launch((TiActivitySupport) activity, settings));
    }

    private class Request implements TiActivityResultHandler {
        final String kind;
        final KrollFunction callback;
        boolean multiple;
        final List<String> paths = new ArrayList<>();
        final List<String> uris = new ArrayList<>();
        final List<KrollDict> entries = new ArrayList<>();
        final Set<String> extensions = new LinkedHashSet<>();
        final AtomicBoolean done = new AtomicBoolean();
        final ContentResolver resolver = TiApplication.getInstance().getContentResolver();
        File source;

        Request(String kind, KrollFunction callback) {
            this.kind = kind;
            this.callback = callback;
        }

        void reply(String code) {
            KrollDict result = new KrollDict();
            boolean ok = code == null;
            result.put("success", ok);
            boolean cancelled = "ERR_USER_CANCELLED".equals(code) || "ERR_NO_SELECTION".equals(code);
            String path = ok && paths.size() == 1 ? paths.get(0) : null;
            String name = path == null ? null : new File(path).getName();
            int dot = name == null ? -1 : name.lastIndexOf('.');
            result.put("canceled", cancelled);
            result.put("cancelled", cancelled);
            result.put("message", code);
            result.put("panel", kind.equals("save") ? "save" : "open");
            result.put("fileName", name);
            result.put("extension", dot > 0 && dot + 1 < name.length() ? name.substring(dot + 1) : null);
            result.put("code", code);
            result.put("selectionType", kind);
            result.put("paths", ok ? paths.toArray() : new Object[0]);
            result.put("uris", ok ? uris.toArray() : new Object[0]);
            result.put("entries", ok ? entries.toArray() : new Object[0]);
            result.put("path", path);
            result.put("uri", ok && uris.size() == 1 ? uris.get(0) : null);
            callback.callAsync(getKrollObject(), new Object[]{result});
        }

        void finish(String code) {
            if (!done.compareAndSet(false, true)) return;
            busy.set(false);
            reply(code);
        }

        void launch(TiActivitySupport host, Map<?, ?> options) {
            try {
                Intent intent;
                Object allow = options.get("allowMultiple");
                if (allow instanceof Number) {
                    double n = ((Number) allow).doubleValue();
                    if (n != 0 && n != 1) throw new IllegalArgumentException();
                    allow = n == 1;
                }
                if (allow != null && !(allow instanceof Boolean)) throw new IllegalArgumentException();
                multiple = kind.equals("documents") || (kind.equals("files") && !Boolean.FALSE.equals(allow));
                if (kind.equals("list")) {
                    Uri tree = folder;
                    if (tree == null || !tree.toString().equals(options.get("uri"))) {
                        finish("ERR_INVALID_OPTIONS");
                        return;
                    }
                    io.execute(() -> list(tree));
                    return;
                } else if (kind.equals("folder")) {
                    intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
                } else if (kind.equals("save")) {
                    Object value = options.get("sourcePath");
                    if (!(value instanceof String)) throw new IllegalArgumentException();
                    String path = (String) value;
                    source = new File(path.startsWith("file://") ? new File(java.net.URI.create(path)).getPath() : path);
                    if (!source.isAbsolute() || !source.isFile() || !source.canRead()) {
                        finish("ERR_INVALID_SOURCE");
                        return;
                    }
                    Object suggested = options.get("defaultName");
                    if (suggested != null && !(suggested instanceof String)) throw new IllegalArgumentException();
                    String name = suggested == null ? "" : ((String) suggested).trim();
                    if (name.isEmpty()) name = source.getName();
                    Object suffix = options.get("defaultExtension");
                    if (suffix != null && extension(name).isEmpty()) name += "." + normalizedExtension(suffix);
                    String mime = mimeFor(name);
                    intent = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(mime == null ? "application/octet-stream" : mime)
                        .putExtra(Intent.EXTRA_TITLE, name);
                } else {
                    intent = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple);
                    setTypes(intent, options.get("allowedContentTypes"), options.get("allowedExtensions"));
                }
                host.launchActivityForResult(intent, host.getUniqueResultCode(), this);
            } catch (IllegalArgumentException e) {
                finish("ERR_INVALID_OPTIONS");
            } catch (RuntimeException e) {
                finish("ERR_UNAVAILABLE");
            }
        }

        void setTypes(Intent intent, Object contentTypes, Object values) {
            Set<String> types = new LinkedHashSet<>();
            if (contentTypes != null) {
                for (Object item : strings(contentTypes)) {
                    String mime = mimeForType((String) item);
                    if (mime != null) types.add(mime);
                }
                if (!types.isEmpty()) {
                    applyTypes(intent, types);
                    return;
                }
                if (values == null) throw new IllegalArgumentException();
            }
            if (values == null) return;
            if (values instanceof Object[] && ((Object[]) values).length == 0) throw new IllegalArgumentException();
            boolean unknown = false;
            for (Object item : strings(values)) {
                String ext = normalizedExtension(item);
                extensions.add(ext);
                String mime = mimeFor("file." + ext);
                if (mime == null) unknown = true;
                else types.add(mime);
            }
            // Providers filter by MIME type. Always verify the actual extension on import.
            if (!unknown) applyTypes(intent, types);
        }

        void applyTypes(Intent intent, Set<String> types) {
            if (types.size() == 1) intent.setType(types.iterator().next());
            else intent.putExtra(Intent.EXTRA_MIME_TYPES, types.toArray(new String[0]));
        }

        @Override public void onError(Activity activity, int requestCode, Exception error) {
            finish("ERR_UNAVAILABLE");
        }

        @Override public void onResult(Activity activity, int requestCode, int resultCode, Intent data) {
            if (resultCode != Activity.RESULT_OK) {
                finish(resultCode == Activity.RESULT_CANCELED ? "ERR_USER_CANCELLED" : "ERR_UNAVAILABLE");
                return;
            }
            Set<Uri> selected = new LinkedHashSet<>();
            ClipData clip = data == null ? null : data.getClipData();
            if (multiple && clip != null) {
                for (int i = 0; i < clip.getItemCount(); i++) selected.add(clip.getItemAt(i).getUri());
            }
            if (selected.isEmpty() && data != null) selected.add(data.getData());
            selected.remove(null);
            if (selected.isEmpty()) { finish("ERR_NO_SELECTION"); return; }
            for (Uri uri : selected) {
                if (!"content".equals(uri.getScheme())) { finish("ERR_IO"); return; }
            }
            io.execute(() -> process(selected));
        }

        void list(Uri tree) {
            Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree));
            String[] projection = {Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE};
            try (Cursor cursor = resolver.query(children, projection, null, null, null)) {
                if (cursor == null) throw new IOException();
                while (cursor.moveToNext()) {
                    KrollDict entry = new KrollDict();
                    entry.put("name", cursor.getString(0));
                    entry.put("isDirectory", Document.MIME_TYPE_DIR.equals(cursor.getString(1)));
                    entries.add(entry);
                }
                uris.add(tree.toString());
                finish(null);
            } catch (IOException | RuntimeException e) {
                finish("ERR_IO");
            }
        }

        void process(Set<Uri> selected) {
            List<File> created = new ArrayList<>();
            String code = null;
            try {
                for (Uri uri : selected) {
                    if (kind.equals("folder")) {
                        if (!DocumentsContract.isTreeUri(uri)) throw new IOException();
                        folder = uri;
                    } else if (source != null) {
                        try (InputStream input = new FileInputStream(source);
                             OutputStream output = resolver.openOutputStream(uri, "wt")) {
                            transfer(input, output);
                        }
                    } else {
                        String name = displayName(uri);
                        if (!extensions.isEmpty() && !extensions.contains(extension(name))) {
                            code = "ERR_FILE_TYPE";
                            break;
                        }
                        File dir = new File(TiApplication.getInstance().getCacheDir(), "dialogs-" + UUID.randomUUID());
                        if (!dir.mkdir()) throw new IOException();
                        File file = new File(dir, name);
                        created.add(file);
                        try (InputStream input = resolver.openInputStream(uri);
                             OutputStream output = new FileOutputStream(file)) {
                            transfer(input, output);
                        }
                        paths.add(file.getAbsolutePath());
                    }
                    uris.add(uri.toString());
                }
            } catch (IOException | RuntimeException e) {
                code = "ERR_IO";
            }
            if (code != null) {
                for (File file : created) {
                    file.delete();
                    file.getParentFile().delete();
                }
            }
            finish(code);
        }

        String displayName(Uri uri) throws IOException {
            try (Cursor cursor = resolver.query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
                String name = cursor != null && cursor.moveToFirst() ? cursor.getString(0) : null;
                if (name == null || name.isEmpty() || name.contains("/") || name.equals(".") || name.equals("..")) throw new IOException();
                return name;
            }
        }
    }

    private static Object[] strings(Object value) {
        Object[] values = value instanceof Object[] ? (Object[]) value : new Object[]{value};
        for (Object item : values) {
            if (!(item instanceof String) || ((String) item).trim().isEmpty()) throw new IllegalArgumentException();
        }
        return values;
    }

    private static String normalizedExtension(Object value) {
        if (!(value instanceof String)) throw new IllegalArgumentException();
        String ext = ((String) value).trim().toLowerCase(Locale.ROOT);
        if (ext.startsWith(".")) ext = ext.substring(1);
        if (!ext.matches("[a-z0-9_-]+")) throw new IllegalArgumentException();
        return ext;
    }

    private static String mimeForType(String type) {
        switch (type.trim()) {
            case "public.image": return "image/*";
            case "public.text": return "text/*";
            case "public.plain-text": return "text/plain";
            case "public.json": return "application/json";
            case "public.png": return "image/png";
            case "public.jpeg": return "image/jpeg";
            case "com.adobe.pdf": return "application/pdf";
            case "public.data": return "*/*";
            default: return null;
        }
    }

    private static String extension(String name) {
        int dot = name.lastIndexOf('.');
        return dot < 0 ? "" : name.substring(dot + 1).toLowerCase(Locale.ROOT);
    }

    private static String mimeFor(String name) {
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension(name));
    }

    private static void transfer(InputStream input, OutputStream output) throws IOException {
        if (input == null || output == null) throw new IOException();
        byte[] buffer = new byte[32768];
        int count;
        while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
    }
}
