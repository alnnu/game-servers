import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import java.util.regex.*;
import java.util.zip.*;

/**
 * Pré-processa um arquivo de estrutura .nbt para uso em Worldgen (Minecraft 26.3+):
 *   1. Remove os cantos quadrados externos de grama/ar (flood-fill a partir dos 4 cantos em Y=0),
 *      preservando o formato orgânico/circular da construção.
 *   2. Adiciona fundação sólida sob as colunas internas (terra + pedra), evitando buracos
 *      de cavernas/carvers sob a base e sob lagos internos.
 *   3. Insere uma âncora minecraft:jigsaw no centro (cx, foundationDepth, cz) com final_state
 *      igual ao bloco original, garantindo alinhamento determinístico no spawn em qualquer rotação.
 *   4. Estende o espaço livre (ar) apenas sobre as colunas internas até clearHeight acima do piso,
 *      evitando copas de árvores flutuando acima da praça sem cortar nada fora do perímetro.
 *
 * Uso: java prepare-lobby-nbt.java <entrada.nbt> <saida.nbt> <anchor_name> [clear_height] [foundation_depth]
 */
class PrepareLobbyNbt {

    static final int TAG_END = 0;
    static final int TAG_BYTE = 1;
    static final int TAG_SHORT = 2;
    static final int TAG_INT = 3;
    static final int TAG_LONG = 4;
    static final int TAG_FLOAT = 5;
    static final int TAG_DOUBLE = 6;
    static final int TAG_BYTE_ARRAY = 7;
    static final int TAG_STRING = 8;
    static final int TAG_LIST = 9;
    static final int TAG_COMPOUND = 10;
    static final int TAG_INT_ARRAY = 11;
    static final int TAG_LONG_ARRAY = 12;

    static final Set<String> TRIM_ABOVE_ALLOWED = Set.of(
        "minecraft:air",
        "minecraft:cave_air",
        "minecraft:void_air",
        "minecraft:structure_void",
        "minecraft:short_grass",
        "minecraft:tall_grass",
        "minecraft:fern",
        "minecraft:large_fern",
        "minecraft:dandelion",
        "minecraft:poppy"
    );

    static final class Tag {
        final int type;
        Object value;
        int listElemType; // somente para TAG_LIST

        Tag(int type, Object value) {
            this.type = type;
            this.value = value;
        }

        static Tag list(int elemType, List<Tag> items) {
            Tag t = new Tag(TAG_LIST, items);
            t.listElemType = elemType;
            return t;
        }

        @SuppressWarnings("unchecked")
        LinkedHashMap<String, Tag> asCompound() {
            return (LinkedHashMap<String, Tag>) value;
        }

        @SuppressWarnings("unchecked")
        List<Tag> asList() {
            return (List<Tag>) value;
        }

        int asInt() {
            return ((Number) value).intValue();
        }

        String asString() {
            return (String) value;
        }
    }

    static Tag readRoot(Path path) throws IOException {
        byte[] raw = Files.readAllBytes(path);
        boolean gzipped = raw.length >= 2 && (raw[0] == (byte) 0x1f) && (raw[1] == (byte) 0x8b);
        InputStream in = new ByteArrayInputStream(raw);
        if (gzipped) {
            in = new GZIPInputStream(in);
        }
        try (DataInputStream dis = new DataInputStream(new BufferedInputStream(in))) {
            int rootType = dis.readUnsignedByte();
            if (rootType != TAG_COMPOUND) {
                throw new IOException("Root NBT tag esperado=10, encontrado=" + rootType);
            }
            readString(dis); // nome do root (geralmente vazio)
            return readPayload(dis, rootType);
        }
    }

    static void writeRoot(Path path, Tag root) throws IOException {
        Files.createDirectories(path.toAbsolutePath().getParent());
        try (DataOutputStream dos = new DataOutputStream(
                new BufferedOutputStream(new GZIPOutputStream(Files.newOutputStream(path))))) {
            dos.writeByte(TAG_COMPOUND);
            writeString(dos, "");
            writePayload(dos, root);
        }
    }

    static String readString(DataInputStream dis) throws IOException {
        int len = dis.readUnsignedShort();
        byte[] buf = dis.readNBytes(len);
        return new String(buf, StandardCharsets.UTF_8);
    }

    static void writeString(DataOutputStream dos, String s) throws IOException {
        byte[] buf = s.getBytes(StandardCharsets.UTF_8);
        dos.writeShort(buf.length);
        dos.write(buf);
    }

    static Tag readPayload(DataInputStream dis, int type) throws IOException {
        switch (type) {
            case TAG_BYTE: return new Tag(TAG_BYTE, dis.readByte());
            case TAG_SHORT: return new Tag(TAG_SHORT, dis.readShort());
            case TAG_INT: return new Tag(TAG_INT, dis.readInt());
            case TAG_LONG: return new Tag(TAG_LONG, dis.readLong());
            case TAG_FLOAT: return new Tag(TAG_FLOAT, dis.readFloat());
            case TAG_DOUBLE: return new Tag(TAG_DOUBLE, dis.readDouble());
            case TAG_BYTE_ARRAY: {
                int len = dis.readInt();
                return new Tag(TAG_BYTE_ARRAY, dis.readNBytes(len));
            }
            case TAG_STRING: return new Tag(TAG_STRING, readString(dis));
            case TAG_LIST: {
                int elemType = dis.readUnsignedByte();
                int len = dis.readInt();
                List<Tag> list = new ArrayList<>(Math.max(len, 0));
                for (int i = 0; i < len; i++) {
                    list.add(readPayload(dis, elemType));
                }
                return Tag.list(elemType, list);
            }
            case TAG_COMPOUND: {
                LinkedHashMap<String, Tag> map = new LinkedHashMap<>();
                while (true) {
                    int childType = dis.readUnsignedByte();
                    if (childType == TAG_END) break;
                    String name = readString(dis);
                    map.put(name, readPayload(dis, childType));
                }
                return new Tag(TAG_COMPOUND, map);
            }
            case TAG_INT_ARRAY: {
                int len = dis.readInt();
                int[] arr = new int[len];
                for (int i = 0; i < len; i++) arr[i] = dis.readInt();
                return new Tag(TAG_INT_ARRAY, arr);
            }
            case TAG_LONG_ARRAY: {
                int len = dis.readInt();
                long[] arr = new long[len];
                for (int i = 0; i < len; i++) arr[i] = dis.readLong();
                return new Tag(TAG_LONG_ARRAY, arr);
            }
            default:
                throw new IOException("Tipo NBT desconhecido: " + type);
        }
    }

    static void writePayload(DataOutputStream dos, Tag tag) throws IOException {
        switch (tag.type) {
            case TAG_BYTE: dos.writeByte((Byte) tag.value); break;
            case TAG_SHORT: dos.writeShort((Short) tag.value); break;
            case TAG_INT: dos.writeInt((Integer) tag.value); break;
            case TAG_LONG: dos.writeLong((Long) tag.value); break;
            case TAG_FLOAT: dos.writeFloat((Float) tag.value); break;
            case TAG_DOUBLE: dos.writeDouble((Double) tag.value); break;
            case TAG_BYTE_ARRAY: {
                byte[] arr = (byte[]) tag.value;
                dos.writeInt(arr.length);
                dos.write(arr);
                break;
            }
            case TAG_STRING: writeString(dos, (String) tag.value); break;
            case TAG_LIST: {
                List<Tag> list = tag.asList();
                dos.writeByte(list.isEmpty() ? (tag.listElemType == 0 ? TAG_END : tag.listElemType) : tag.listElemType);
                dos.writeInt(list.size());
                for (Tag item : list) {
                    writePayload(dos, item);
                }
                break;
            }
            case TAG_COMPOUND: {
                for (Map.Entry<String, Tag> e : tag.asCompound().entrySet()) {
                    dos.writeByte(e.getValue().type);
                    writeString(dos, e.getKey());
                    writePayload(dos, e.getValue());
                }
                dos.writeByte(TAG_END);
                break;
            }
            case TAG_INT_ARRAY: {
                int[] arr = (int[]) tag.value;
                dos.writeInt(arr.length);
                for (int v : arr) dos.writeInt(v);
                break;
            }
            case TAG_LONG_ARRAY: {
                long[] arr = (long[]) tag.value;
                dos.writeInt(arr.length);
                for (long v : arr) dos.writeLong(v);
                break;
            }
            default:
                throw new IOException("Tipo NBT inválido ao gravar: " + tag.type);
        }
    }

    static String getPaletteBlockName(LinkedHashMap<String, Tag> entry) {
        if (entry.containsKey("Name")) return entry.get("Name").asString();
        if (entry.containsKey("id")) return entry.get("id").asString();
        return "minecraft:air";
    }

    static String formatBlockState(LinkedHashMap<String, Tag> entry) {
        String name = getPaletteBlockName(entry);
        Tag propsTag = entry.containsKey("Properties") ? entry.get("Properties") : entry.get("properties");
        if (propsTag == null || propsTag.asCompound().isEmpty()) {
            return name;
        }
        StringBuilder sb = new StringBuilder(name).append('[');
        boolean first = true;
        for (Map.Entry<String, Tag> e : propsTag.asCompound().entrySet()) {
            if (!first) sb.append(',');
            first = false;
            sb.append(e.getKey()).append('=').append(e.getValue().asString());
        }
        sb.append(']');
        return sb.toString();
    }

    static Tag makeBlockEntry(int x, int y, int z, int state, Tag nbt) {
        LinkedHashMap<String, Tag> map = new LinkedHashMap<>();
        List<Tag> pos = new ArrayList<>(3);
        pos.add(new Tag(TAG_INT, x));
        pos.add(new Tag(TAG_INT, y));
        pos.add(new Tag(TAG_INT, z));
        map.put("pos", Tag.list(TAG_INT, pos));
        map.put("state", new Tag(TAG_INT, state));
        if (nbt != null) {
            map.put("nbt", nbt);
        }
        return new Tag(TAG_COMPOUND, map);
    }

    static final Map<String, String> VANILLA_DENSITY_FILES = Map.of(
        "data/minecraft/worldgen/density_function/overworld/final_density.json", "vanilla_final_density.json",
        "data/minecraft/worldgen/density_function/overworld/preliminary_surface_level.json", "raw_preliminary_surface_level.json",
        "data/minecraft/worldgen/density_function/overworld/continents.json", "raw_continents.json",
        "data/minecraft/worldgen/density_function/overworld/ridges.json", "raw_ridges.json",
        "data/minecraft/worldgen/density_function/overworld/temperature.json", "raw_temperature.json",
        "data/minecraft/worldgen/density_function/overworld/vegetation.json", "raw_vegetation.json",
        "data/minecraft/worldgen/density_function/overworld/erosion.json", "raw_erosion.json"
    );

    static int extractFromServerZip(ZipInputStream zis, Path outDir) throws IOException {
        int packFormat = -1;
        ZipEntry entry;
        while ((entry = zis.getNextEntry()) != null) {
            String name = entry.getName();
            if ("version.json".equals(name)) {
                String json = new String(zis.readAllBytes(), StandardCharsets.UTF_8);
                Matcher m = Pattern.compile("\"data_major\"\\s*:\\s*(\\d+)").matcher(json);
                if (m.find()) {
                    packFormat = Integer.parseInt(m.group(1));
                } else {
                    Matcher m2 = Pattern.compile("\"data\"\\s*:\\s*(\\d+)").matcher(json);
                    if (m2.find()) packFormat = Integer.parseInt(m2.group(1));
                }
            } else if (VANILLA_DENSITY_FILES.containsKey(name)) {
                byte[] content = zis.readAllBytes();
                Files.createDirectories(outDir);
                Files.write(outDir.resolve(VANILLA_DENSITY_FILES.get(name)), content);
            }
            zis.closeEntry();
        }
        return packFormat;
    }

    static void runExtractVanilla(Path dataDir, Path outDir) throws IOException {
        int packFormat = -1;
        Path serverJar = null;
        Path versionsDir = dataDir.resolve("versions");
        if (Files.isDirectory(versionsDir)) {
            try (var stream = Files.walk(versionsDir, 3)) {
                serverJar = stream
                    .filter(p -> Files.isRegularFile(p) && p.getFileName().toString().startsWith("server-") && p.getFileName().toString().endsWith(".jar"))
                    .max(Comparator.comparingLong(p -> {
                        try { return Files.getLastModifiedTime(p).toMillis(); } catch (IOException e) { return 0L; }
                    }))
                    .orElse(null);
            }
        }
        if (serverJar != null) {
            try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(Files.newInputStream(serverJar)))) {
                packFormat = extractFromServerZip(zis, outDir);
            }
        } else if (Files.isDirectory(dataDir)) {
            Path bundlerJar;
            try (var stream = Files.list(dataDir)) {
                bundlerJar = stream
                    .filter(p -> Files.isRegularFile(p) && p.getFileName().toString().startsWith("minecraft_server.") && p.getFileName().toString().endsWith(".jar"))
                    .max(Comparator.comparingLong(p -> {
                        try { return Files.getLastModifiedTime(p).toMillis(); } catch (IOException e) { return 0L; }
                    }))
                    .orElse(null);
            }
            if (bundlerJar != null) {
                try (ZipFile zf = new ZipFile(bundlerJar.toFile())) {
                    ZipEntry vj = zf.getEntry("version.json");
                    if (vj != null) {
                        String json = new String(zf.getInputStream(vj).readAllBytes(), StandardCharsets.UTF_8);
                        Matcher m = Pattern.compile("\"data_major\"\\s*:\\s*(\\d+)").matcher(json);
                        if (m.find()) packFormat = Integer.parseInt(m.group(1));
                    }
                    Enumeration<? extends ZipEntry> entries = zf.entries();
                    while (entries.hasMoreElements()) {
                        ZipEntry e = entries.nextElement();
                        if (e.getName().startsWith("META-INF/versions/") && e.getName().endsWith(".jar")) {
                            try (ZipInputStream inner = new ZipInputStream(new BufferedInputStream(zf.getInputStream(e)))) {
                                int innerPf = extractFromServerZip(inner, outDir);
                                if (innerPf > 0) packFormat = innerPf;
                            }
                            break;
                        }
                    }
                }
            }
        }
        if (packFormat > 0) {
            System.out.println("PACK_FORMAT=" + packFormat);
        }
    }

    static void runReadOps(Path dataDir) throws IOException {
        Path opsFile = dataDir.resolve("ops.json");
        if (!Files.isRegularFile(opsFile)) return;
        String json = Files.readString(opsFile, StandardCharsets.UTF_8);
        Matcher m = Pattern.compile("\"name\"\\s*:\\s*\"([^\"]+)\"").matcher(json);
        Set<String> seen = new LinkedHashSet<>();
        while (m.find()) {
            String name = m.group(1).trim();
            if (name.matches("[A-Za-z0-9_]{1,32}") && seen.add(name)) {
                System.out.println(name);
            }
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length >= 3 && "--extract-vanilla".equals(args[0])) {
            runExtractVanilla(Path.of(args[1]), Path.of(args[2]));
            return;
        }
        if (args.length >= 2 && "--read-ops".equals(args[0])) {
            runReadOps(Path.of(args[1]));
            return;
        }
        if (args.length < 3) {
            System.err.println("Uso: java PrepareLobbyNbt <entrada.nbt> <saida.nbt> <anchor_name> [clear_height]");
            System.exit(1);
        }
        Path inPath = Path.of(args[0]);
        Path outPath = Path.of(args[1]);
        String anchorName = args[2];
        int clearHeight = args.length >= 4 ? Integer.parseInt(args[3]) : 36;
        int foundationDepth = args.length >= 5 ? Integer.parseInt(args[4]) : 8;

        Tag root = readRoot(inPath);
        LinkedHashMap<String, Tag> rootMap = root.asCompound();

        List<Tag> sizeList = rootMap.get("size").asList();
        int sx = sizeList.get(0).asInt();
        int sy = sizeList.get(1).asInt();
        int sz = sizeList.get(2).asInt();
        int topSy = Math.max(sy, clearHeight);
        int targetSy = foundationDepth + topSy;

        List<Tag> palette = rootMap.get("palette").asList();
        List<Tag> blocks = rootMap.get("blocks").asList();

        boolean useLowercasePaletteKeys = !palette.isEmpty() && palette.get(0).asCompound().containsKey("id");
        String nameKey = useLowercasePaletteKeys ? "id" : "Name";
        String propsKey = useLowercasePaletteKeys ? "properties" : "Properties";

        String[] paletteNames = new String[palette.size()];
        int airIdx = -1;
        int dirtIdx = -1;
        int stoneIdx = -1;
        for (int i = 0; i < palette.size(); i++) {
            paletteNames[i] = getPaletteBlockName(palette.get(i).asCompound());
            if ("minecraft:air".equals(paletteNames[i]) && airIdx < 0) airIdx = i;
            if ("minecraft:dirt".equals(paletteNames[i]) && dirtIdx < 0) dirtIdx = i;
            if ("minecraft:stone".equals(paletteNames[i]) && stoneIdx < 0) stoneIdx = i;
        }
        if (airIdx < 0) {
            LinkedHashMap<String, Tag> entry = new LinkedHashMap<>();
            entry.put(nameKey, new Tag(TAG_STRING, "minecraft:air"));
            airIdx = palette.size();
            palette.add(new Tag(TAG_COMPOUND, entry));
        }
        if (dirtIdx < 0) {
            LinkedHashMap<String, Tag> entry = new LinkedHashMap<>();
            entry.put(nameKey, new Tag(TAG_STRING, "minecraft:dirt"));
            dirtIdx = palette.size();
            palette.add(new Tag(TAG_COMPOUND, entry));
        }
        if (stoneIdx < 0) {
            LinkedHashMap<String, Tag> entry = new LinkedHashMap<>();
            entry.put(nameKey, new Tag(TAG_STRING, "minecraft:stone"));
            stoneIdx = palette.size();
            palette.add(new Tag(TAG_COMPOUND, entry));
        }

        // Indexa blocos por (x, y, z)
        String[][] y0Block = new String[sx][sz];
        boolean[][] colTrimEligible = new boolean[sx][sz];
        for (int x = 0; x < sx; x++) Arrays.fill(colTrimEligible[x], true);

        Map<Long, Tag> existingBlocks = new HashMap<>(blocks.size() * 2);
        for (Tag b : blocks) {
            LinkedHashMap<String, Tag> bm = b.asCompound();
            List<Tag> pos = bm.get("pos").asList();
            int x = pos.get(0).asInt();
            int y = pos.get(1).asInt();
            int z = pos.get(2).asInt();
            int state = bm.get("state").asInt();
            String bname = state < paletteNames.length ? paletteNames[state] : "minecraft:air";
            long key = (((long) x) << 32) | (((long) y) << 16) | (z & 0xFFFFL);
            existingBlocks.put(key, b);

            if (y == 0) {
                y0Block[x][z] = bname;
                if (!"minecraft:grass_block".equals(bname)) {
                    colTrimEligible[x][z] = false;
                }
            } else if (!TRIM_ABOVE_ALLOWED.contains(bname)) {
                colTrimEligible[x][z] = false;
            }
        }
        for (int x = 0; x < sx; x++) {
            for (int z = 0; z < sz; z++) {
                if (y0Block[x][z] == null) colTrimEligible[x][z] = false;
            }
        }

        // Flood-fill a partir dos 4 cantos para detectar cantos quadrados externos de mapa plano
        boolean[][] exterior = new boolean[sx][sz];
        ArrayDeque<int[]> queue = new ArrayDeque<>();
        int[][] corners = {{0, 0}, {sx - 1, 0}, {0, sz - 1}, {sx - 1, sz - 1}};
        for (int[] c : corners) {
            int cx = c[0], cz = c[1];
            if (colTrimEligible[cx][cz] && !exterior[cx][cz]) {
                exterior[cx][cz] = true;
                queue.add(new int[]{cx, cz});
            }
        }
        int trimmedCount = 0;
        int[][] dirs = {{-1, 0}, {1, 0}, {0, -1}, {0, 1}};
        while (!queue.isEmpty()) {
            int[] cur = queue.poll();
            trimmedCount++;
            for (int[] d : dirs) {
                int nx = cur[0] + d[0];
                int nz = cur[1] + d[1];
                if (nx >= 0 && nx < sx && nz >= 0 && nz < sz && !exterior[nx][nz] && colTrimEligible[nx][nz]) {
                    exterior[nx][nz] = true;
                    queue.add(new int[]{nx, nz});
                }
            }
        }

        // Segurança: se o flood-fill consumisse >= 50% da área (ex.: construção sem anel fechado), não recorta
        if (trimmedCount >= (sx * sz) / 2) {
            for (int x = 0; x < sx; x++) Arrays.fill(exterior[x], false);
            trimmedCount = 0;
        }

        // Calcula o centro e insere o bloco minecraft:jigsaw na paleta
        int centerX = sx / 2;
        int centerZ = sz / 2;
        long centerKey = (((long) centerX) << 32) | (centerZ & 0xFFFFL);
        Tag centerOrig = existingBlocks.get(centerKey);
        String finalState = "minecraft:stone";
        if (centerOrig != null) {
            int origStateIdx = centerOrig.asCompound().get("state").asInt();
            finalState = formatBlockState(palette.get(origStateIdx).asCompound());
        }

        LinkedHashMap<String, Tag> jigsawProps = new LinkedHashMap<>();
        jigsawProps.put("orientation", new Tag(TAG_STRING, "up_north"));
        LinkedHashMap<String, Tag> jigsawPaletteEntry = new LinkedHashMap<>();
        jigsawPaletteEntry.put(nameKey, new Tag(TAG_STRING, "minecraft:jigsaw"));
        jigsawPaletteEntry.put(propsKey, new Tag(TAG_COMPOUND, jigsawProps));
        int jigsawIdx = palette.size();
        palette.add(new Tag(TAG_COMPOUND, jigsawPaletteEntry));

        LinkedHashMap<String, Tag> jigsawNbtMap = new LinkedHashMap<>();
        jigsawNbtMap.put("id", new Tag(TAG_STRING, "minecraft:jigsaw"));
        jigsawNbtMap.put("name", new Tag(TAG_STRING, anchorName));
        jigsawNbtMap.put("target", new Tag(TAG_STRING, "minecraft:empty"));
        jigsawNbtMap.put("pool", new Tag(TAG_STRING, "minecraft:empty"));
        jigsawNbtMap.put("joint", new Tag(TAG_STRING, "rollable"));
        jigsawNbtMap.put("final_state", new Tag(TAG_STRING, finalState));
        Tag jigsawNbt = new Tag(TAG_COMPOUND, jigsawNbtMap);

        // Reconstrói lista de blocos:
        // - omite colunas externas;
        // - adiciona fundação sólida (Y = 0..foundationDepth-1) sob as colunas internas;
        // - desloca blocos originais em +foundationDepth e substitui o centro pela âncora jigsaw;
        // - preenche ar acima da construção interna até targetSy.
        List<Tag> newBlocks = new ArrayList<>(blocks.size() + sx * sz * (foundationDepth + Math.max(0, topSy - sy)));
        double maxInnerRadius = 0.0;

        if (foundationDepth > 0) {
            for (int x = 0; x < sx; x++) {
                for (int z = 0; z < sz; z++) {
                    if (exterior[x][z]) continue;
                    for (int y = 0; y < foundationDepth; y++) {
                        int fillState = (y >= foundationDepth - 3) ? dirtIdx : stoneIdx;
                        newBlocks.add(makeBlockEntry(x, y, z, fillState, null));
                    }
                }
            }
        }

        for (Tag b : blocks) {
            LinkedHashMap<String, Tag> bm = b.asCompound();
            List<Tag> pos = bm.get("pos").asList();
            int x = pos.get(0).asInt();
            int y = pos.get(1).asInt();
            int z = pos.get(2).asInt();
            if (exterior[x][z]) {
                continue; // omite blocos dos 4 cantos externos
            }
            if (y == 0) {
                double r = Math.hypot(x - centerX, z - centerZ);
                if (r > maxInnerRadius) maxInnerRadius = r;
            }
            int shiftedY = y + foundationDepth;
            if (x == centerX && y == 0 && z == centerZ) {
                newBlocks.add(makeBlockEntry(centerX, shiftedY, centerZ, jigsawIdx, jigsawNbt));
            } else {
                pos.set(1, new Tag(TAG_INT, shiftedY));
                newBlocks.add(b);
            }
        }

        // Caso (centerX, 0, centerZ) não estivesse em blocks (raro), garante a âncora
        if (centerOrig == null) {
            newBlocks.add(makeBlockEntry(centerX, foundationDepth, centerZ, jigsawIdx, jigsawNbt));
        }

        // Estende ar limpo acima das colunas internas até targetSy (limpa copas de árvores)
        for (int x = 0; x < sx; x++) {
            for (int z = 0; z < sz; z++) {
                if (exterior[x][z]) continue;
                for (int y = sy + foundationDepth; y < targetSy; y++) {
                    newBlocks.add(makeBlockEntry(x, y, z, airIdx, null));
                }
            }
        }

        // Desloca também as entidades (ex.: peixes do lago interno) em +foundationDepth
        List<Tag> entitiesList;
        if (rootMap.containsKey("entities")) {
            entitiesList = rootMap.get("entities").asList();
        } else {
            entitiesList = new ArrayList<>();
            rootMap.put("entities", Tag.list(TAG_COMPOUND, entitiesList));
        }
        if (foundationDepth > 0) {
            for (Tag ent : entitiesList) {
                LinkedHashMap<String, Tag> em = ent.asCompound();
                if (em.containsKey("pos")) {
                    List<Tag> epos = em.get("pos").asList();
                    double ey = ((Number) epos.get(1).value).doubleValue();
                    epos.set(1, new Tag(TAG_DOUBLE, ey + foundationDepth));
                }
                if (em.containsKey("blockPos")) {
                    List<Tag> ebpos = em.get("blockPos").asList();
                    int eby = ebpos.get(1).asInt();
                    ebpos.set(1, new Tag(TAG_INT, eby + foundationDepth));
                }
            }
        }

        // Adiciona uma entidade minecraft:marker no centro exato (centerX+0.5, foundationDepth+1, centerZ+0.5)
        // com a tag "lobby_center" para referenciar a Safe Zone e a limpeza única de folhagem sem lag.
        LinkedHashMap<String, Tag> markerNbt = new LinkedHashMap<>();
        markerNbt.put("id", new Tag(TAG_STRING, "minecraft:marker"));
        List<Tag> markerTags = new ArrayList<>(1);
        markerTags.add(new Tag(TAG_STRING, "lobby_center"));
        markerNbt.put("Tags", Tag.list(TAG_STRING, markerTags));

        LinkedHashMap<String, Tag> markerEntity = new LinkedHashMap<>();
        List<Tag> mPos = new ArrayList<>(3);
        mPos.add(new Tag(TAG_DOUBLE, centerX + 0.5));
        mPos.add(new Tag(TAG_DOUBLE, (double) (foundationDepth + 1)));
        mPos.add(new Tag(TAG_DOUBLE, centerZ + 0.5));
        markerEntity.put("pos", Tag.list(TAG_DOUBLE, mPos));

        List<Tag> mBlockPos = new ArrayList<>(3);
        mBlockPos.add(new Tag(TAG_INT, centerX));
        mBlockPos.add(new Tag(TAG_INT, foundationDepth + 1));
        mBlockPos.add(new Tag(TAG_INT, centerZ));
        markerEntity.put("blockPos", Tag.list(TAG_INT, mBlockPos));
        markerEntity.put("nbt", new Tag(TAG_COMPOUND, markerNbt));
        entitiesList.add(new Tag(TAG_COMPOUND, markerEntity));

        // Atualiza size[1] e blocks no root
        sizeList.set(1, new Tag(TAG_INT, targetSy));
        rootMap.put("blocks", Tag.list(TAG_COMPOUND, newBlocks));

        writeRoot(outPath, root);

        System.out.println("SIZE_X=" + sx);
        System.out.println("SIZE_Y=" + targetSy);
        System.out.println("SIZE_Z=" + sz);
        System.out.println("TRIMMED_COLUMNS=" + trimmedCount);
        System.out.println("INNER_RADIUS=" + (int) Math.ceil(maxInnerRadius));
        System.out.println("FOUNDATION_DEPTH=" + foundationDepth);
        System.out.println("ANCHOR_FINAL_STATE=" + finalState);
    }
}
