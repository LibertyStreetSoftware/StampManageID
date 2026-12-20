import com.healthmarketscience.jackcess.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.Base64;

// Stream data without putting a second copy of the user's inventory on disk.
class ReadStampData {
    static String encode(String value) {
        return Base64.getEncoder().encodeToString(value.getBytes(StandardCharsets.UTF_8));
    }
    public static void main(String[] args) throws IOException {
        try (Database db = new DatabaseBuilder(new File(args[0])).setReadOnly(true).open();
             PrintWriter out = new PrintWriter(new BufferedWriter(new OutputStreamWriter(System.out, StandardCharsets.UTF_8)))) {
            db.setDateTimeType(DateTimeType.LOCAL_DATE_TIME);
            for (String name : db.getTableNames()) {
                Table table = db.getTable(name);
                out.print("T\t" + encode(name) + "\t" + table.getRowCount());
                for (Column c : table.getColumns()) out.print("\t" + encode(c.getName()) + ":" + c.getType());
                out.println();
                int count = 0;
                for (Row row : table) {
                    StringBuilder line = new StringBuilder("R");
                    for (Column c : table.getColumns()) {
                        Object v = row.get(c.getName());
                        line.append('\t');
                        if (v == null) line.append('-');
                        else if (v instanceof Boolean b) line.append(b ? 1 : 0);
                        else if (v instanceof Byte b) line.append(Byte.toUnsignedInt(b));
                        else if (v instanceof Number) line.append(v);
                        else if (v instanceof byte[] bytes) line.append(Base64.getEncoder().encodeToString(bytes));
                        else line.append(encode(v.toString()));
                    }
                    out.println(line);
                    count++;
                }
                out.println("E\t" + count);
                if (out.checkError()) throw new IOException("Export failed");
            }
        }
    }
}
