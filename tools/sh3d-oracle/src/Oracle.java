import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.math.BigDecimal;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

import com.eteks.sweethome3d.io.DefaultUserPreferences;
import com.eteks.sweethome3d.io.HomeFileRecorder;
import com.eteks.sweethome3d.model.Baseboard;
import com.eteks.sweethome3d.model.CatalogDoorOrWindow;
import com.eteks.sweethome3d.model.CatalogPieceOfFurniture;
import com.eteks.sweethome3d.model.Content;
import com.eteks.sweethome3d.model.DamagedHomeRecorderException;
import com.eteks.sweethome3d.model.DimensionLine;
import com.eteks.sweethome3d.model.Home;
import com.eteks.sweethome3d.model.HomeDoorOrWindow;
import com.eteks.sweethome3d.model.HomeFurnitureGroup;
import com.eteks.sweethome3d.model.HomePieceOfFurniture;
import com.eteks.sweethome3d.model.Label;
import com.eteks.sweethome3d.model.Level;
import com.eteks.sweethome3d.model.Room;
import com.eteks.sweethome3d.model.Sash;
import com.eteks.sweethome3d.model.UserPreferences;
import com.eteks.sweethome3d.model.Wall;
import com.eteks.sweethome3d.tools.URLContent;

public class Oracle {
  private static final float[][] IDENTITY_ROTATION = {
      {1f, 0f, 0f},
      {0f, 1f, 0f},
      {0f, 0f, 1f}
  };

  public static void main(String[] args) {
    if (args.length < 1) {
      printErrorAndExit("Usage: Oracle <summary|make-fixtures|wall-points|make-fixture-f4> ...");
      return;
    }

    String cmd = args[0];
    if ("summary".equals(cmd)) {
      runSummary(args);
    } else if ("make-fixtures".equals(cmd)) {
      runMakeFixtures(args);
    } else if ("wall-points".equals(cmd)) {
      runWallPoints(args);
    } else if ("make-fixture-f4".equals(cmd)) {
      runMakeFixtureF4(args);
    } else if ("catalog-place".equals(cmd)) {
      runCatalogPlace(args);
    } else if ("catalog-export".equals(cmd)) {
      runCatalogExport(args);
    } else if ("make-background".equals(cmd)) {
      runMakeBackground(args);
    } else {
      printErrorAndExit("Unknown command: " + cmd);
    }
  }

  private static HomeFileRecorder createGuiRecorder(UserPreferences prefs, boolean preferXmlEntry) {
    // Matches SweetHome3D.java:199: new HomeFileRecorder(0, false, getUserPreferences(), false, true, true)
    return new HomeFileRecorder(0, false, prefs, false, preferXmlEntry, true);
  }

  private static void runSummary(String[] args) {
    boolean preferXml = true;
    String filePath = null;

    for (int i = 1; i < args.length; i++) {
      if ("--prefer-xml".equals(args[i])) {
        if (i + 1 >= args.length) {
          printErrorAndExit("Missing value for --prefer-xml");
          return;
        }
        String val = args[++i];
        if (!"true".equals(val) && !"false".equals(val)) {
          printErrorAndExit("Invalid --prefer-xml value: " + val);
          return;
        }
        preferXml = Boolean.parseBoolean(val);
      } else if (filePath == null) {
        filePath = args[i];
      } else {
        printErrorAndExit("Unexpected argument: " + args[i]);
        return;
      }
    }

    if (filePath == null) {
      printErrorAndExit("Missing file path for summary");
      return;
    }

    try {
      UserPreferences prefs = new DefaultUserPreferences();
      HomeFileRecorder recorder = createGuiRecorder(prefs, preferXml);
      try {
        Home home = recorder.readHome(filePath);
        System.out.println(buildSummaryJson(home, false));
      } catch (DamagedHomeRecorderException ex) {
        Home damagedHome = ex.getDamagedHome();
        if (damagedHome != null) {
          System.out.println(buildSummaryJson(damagedHome, true));
        } else {
          System.out.println("{\"ok\":false,\"damaged\":true,\"error\":" + jsonString(errorMessage(ex)) + "}");
          System.exit(2);
        }
      }
    } catch (Exception ex) {
      printErrorAndExit(errorMessage(ex));
    }
  }

  private static void runMakeFixtures(String[] args) {
    if (args.length != 2) {
      printErrorAndExit("Usage: Oracle make-fixtures <output-dir>");
      return;
    }
    File outDir = new File(args[1]);
    if (!outDir.exists() && !outDir.mkdirs()) {
      printErrorAndExit("Could not create directory: " + outDir.getAbsolutePath());
      return;
    }

    try {
      UserPreferences prefs = new DefaultUserPreferences();
      HomeFileRecorder recorder = createGuiRecorder(prefs, true);

      Home f1 = buildF1("f1");
      recorder.writeHome(f1, new File(outDir, "f1-walls.sh3d").getAbsolutePath());

      File cubeZip = createTempCubeZip();
      URLContent cubeContent = new URLContent(new URL("jar:" + cubeZip.toURI().toURL() + "!/cube.obj"));

      Home f2 = buildF1("f2");
      addF2Furniture(f2, cubeContent);
      recorder.writeHome(f2, new File(outDir, "f2-furniture.sh3d").getAbsolutePath());

      Home f3 = buildF3();
      recorder.writeHome(f3, new File(outDir, "f3-levels.sh3d").getAbsolutePath());
    } catch (Exception ex) {
      printErrorAndExit(errorMessage(ex));
    }
  }

  private static void runWallPoints(String[] args) {
    if (args.length != 2) {
      printErrorAndExit("Usage: Oracle wall-points <file.sh3d>");
      return;
    }
    String filePath = args[1];
    try {
      UserPreferences prefs = new DefaultUserPreferences();
      HomeFileRecorder recorder = createGuiRecorder(prefs, true);
      Home home;
      try {
        home = recorder.readHome(filePath);
      } catch (DamagedHomeRecorderException ex) {
        Home damagedHome = ex.getDamagedHome();
        if (damagedHome != null) {
          home = damagedHome;
        } else {
          printErrorAndExit(errorMessage(ex));
          return;
        }
      }

      StringBuilder sb = new StringBuilder();
      sb.append("{");
      boolean firstWall = true;
      for (Wall w : home.getWalls()) {
        if (!firstWall) sb.append(",");
        firstWall = false;
        sb.append(jsonString(w.getId())).append(":[");
        float[][] pts = w.getPoints();
        for (int i = 0; i < pts.length; i++) {
          if (i > 0) sb.append(",");
          sb.append("[").append(jsonFloat(pts[i][0])).append(",").append(jsonFloat(pts[i][1])).append("]");
        }
        sb.append("]");
      }
      sb.append("}");
      System.out.println(sb.toString());
    } catch (Exception ex) {
      printErrorAndExit(errorMessage(ex));
    }
  }

  // catalog-place <library.sh3f|-> <out.sh3d> <catalogId>...
  // Loads the default catalog plus an optional plug-in library, adds each requested catalog piece to an empty
  // home the way the GUI does (HomeDoorOrWindow / HomeLight / HomePieceOfFurniture), saves it.
  private static void runCatalogPlace(String[] args) {
    if (args.length < 4) {
      printErrorAndExit("Usage: Oracle catalog-place <library.sh3f|-> <out.sh3d> <catalogId>...");
      return;
    }
    try {
      com.eteks.sweethome3d.io.DefaultFurnitureCatalog catalog = "-".equals(args[1])
          ? new com.eteks.sweethome3d.io.DefaultFurnitureCatalog()
          : new com.eteks.sweethome3d.io.DefaultFurnitureCatalog(new URL[] {new File(args[1]).toURI().toURL()}, null);
      Home home = new Home();
      float x = 100;
      StringBuilder found = new StringBuilder();
      for (int i = 3; i < args.length; i++) {
        CatalogPieceOfFurniture match = null;
        for (com.eteks.sweethome3d.model.FurnitureCategory cat : catalog.getCategories()) {
          for (CatalogPieceOfFurniture p : cat.getFurniture()) {
            if (args[i].equals(p.getId())) {
              match = p;
            }
          }
        }
        if (match == null) {
          printErrorAndExit("Unknown catalog id: " + args[i]);
          return;
        }
        HomePieceOfFurniture piece = new com.eteks.sweethome3d.viewcontroller.FurnitureController(
            home, new DefaultUserPreferences(), null).createHomePieceOfFurniture(match);
        piece.setX(x);
        piece.setY(200);
        x += 200;
        home.addPieceOfFurniture(piece);
        found.append(found.length() == 0 ? "" : ",").append(jsonString(match.getId()));
      }
      createGuiRecorder(new DefaultUserPreferences(), true).writeHome(home, args[2]);
      System.out.println("{\"ok\":true,\"placed\":[" + found + "]}");
    } catch (Exception ex) {
      printErrorAndExit(errorMessage(ex));
    }
  }

  // catalog-export <library.sh3f|-> <out.sh3d> <out.json>
  // Places every piece of the catalog (default catalog with "-", else only the plug-in library) in one home,
  // saved by the real recorder, and writes the localized catalog metadata (category, name, tags...) as JSON.
  // tools/catalog-build turns the result into per-piece packages: SH3D itself decides every Home.xml attribute.
  private static void runCatalogExport(String[] args) {
    if (args.length != 4) {
      printErrorAndExit("Usage: Oracle catalog-export <library.sh3f|-> <out.sh3d> <out.json>");
      return;
    }
    try {
      com.eteks.sweethome3d.io.DefaultFurnitureCatalog catalog = "-".equals(args[1])
          ? new com.eteks.sweethome3d.io.DefaultFurnitureCatalog()
          : new com.eteks.sweethome3d.io.DefaultFurnitureCatalog(new URL[] {new File(args[1]).toURI().toURL()}, null);
      Home home = new Home();
      com.eteks.sweethome3d.viewcontroller.FurnitureController controller =
          new com.eteks.sweethome3d.viewcontroller.FurnitureController(home, new DefaultUserPreferences(), null);
      StringBuilder json = new StringBuilder("[");
      float x = 0;
      for (com.eteks.sweethome3d.model.FurnitureCategory cat : catalog.getCategories()) {
        for (CatalogPieceOfFurniture p : cat.getFurniture()) {
          // Same factory as a drop from the catalog in the GUI (door, light, shelf unit or plain piece).
          HomePieceOfFurniture piece = controller.createHomePieceOfFurniture(p);
          piece.setX(x);
          piece.setY(0);
          x += 100;
          home.addPieceOfFurniture(piece);
          if (json.length() > 1) {
            json.append(",\n");
          }
          StringBuilder tags = new StringBuilder();
          if (p.getTags() != null) {
            for (String t : p.getTags()) {
              tags.append(tags.length() == 0 ? "" : ",").append(jsonString(t));
            }
          }
          json.append("{\"id\":").append(jsonString(p.getId()))
              .append(",\"name\":").append(jsonString(p.getName()))
              .append(",\"category\":").append(jsonString(cat.getName()))
              .append(",\"description\":").append(jsonString(p.getDescription() == null ? "" : p.getDescription()))
              .append(",\"information\":").append(jsonString(p.getInformation() == null ? "" : p.getInformation()))
              .append(",\"creator\":").append(jsonString(p.getCreator() == null ? "" : p.getCreator()))
              .append(",\"license\":").append(jsonString(p.getLicense() == null ? "" : p.getLicense()))
              .append(",\"creationDate\":").append(p.getCreationDate() == null ? "null" : p.getCreationDate().toString())
              .append(",\"tags\":[").append(tags).append("]}");
        }
      }
      json.append("]\n");
      createGuiRecorder(new DefaultUserPreferences(), true).writeHome(home, args[2]);
      try (FileOutputStream out = new FileOutputStream(args[3])) {
        out.write(json.toString().getBytes(StandardCharsets.UTF_8));
      }
      System.out.println("{\"ok\":true,\"pieces\":" + home.getFurniture().size() + "}");
    } catch (Exception ex) {
      printErrorAndExit(errorMessage(ex));
    }
  }

  // make-background <image> <out.sh3d> : home with a background image (scale 500 cm between pixels (10,20) and
  // (110,20), origin (30,40)) and a level "Etage" with its own background image, to learn the Home.xml form.
  private static void runMakeBackground(String[] args) {
    try {
      Home home = new Home();
      Content image = new URLContent(new File(args[1]).toURI().toURL());
      home.setBackgroundImage(new com.eteks.sweethome3d.model.BackgroundImage(image, 500f, 10f, 20f, 110f, 20f, 30f, 40f));
      Level level = new Level("Etage", 250, 12, 250);
      home.addLevel(level);
      level.setBackgroundImage(new com.eteks.sweethome3d.model.BackgroundImage(image, 300f, 0f, 0f, 50f, 0f, 0f, 0f, false));
      createGuiRecorder(new DefaultUserPreferences(), true).writeHome(home, args[2]);
      System.out.println("{\"ok\":true}");
    } catch (Exception ex) {
      printErrorAndExit(errorMessage(ex));
    }
  }

  private static void runMakeFixtureF4(String[] args) {
    if (args.length != 2) {
      printErrorAndExit("Usage: Oracle make-fixture-f4 <output-dir>");
      return;
    }
    File outDir = new File(args[1]);
    if (!outDir.exists() && !outDir.mkdirs()) {
      printErrorAndExit("Could not create directory: " + outDir.getAbsolutePath());
      return;
    }
    try {
      UserPreferences prefs = new DefaultUserPreferences();
      HomeFileRecorder recorder = createGuiRecorder(prefs, true);
      Home f4 = buildF4();
      recorder.writeHome(f4, new File(outDir, "f4-angles.sh3d").getAbsolutePath());
    } catch (Exception ex) {
      printErrorAndExit(errorMessage(ex));
    }
  }

  private static Home buildF4() {
    Home home = new Home(250f);
    home.setName("f4");

    Wall p1 = new Wall("wall-p1", 0f, 0f, 500f, 0f, 12f, 250f);
    Wall p2 = new Wall("wall-p2", 500f, 0f, 650f, 250f, 12f, 250f);
    Wall p3 = new Wall("wall-p3", 650f, 250f, 300f, 450f, 12f, 250f);
    Wall p4 = new Wall("wall-p4", 300f, 450f, -100f, 250f, 12f, 250f);
    Wall p5 = new Wall("wall-p5", -100f, 250f, 0f, 0f, 12f, 250f);
    p1.setWallAtStart(p5); p1.setWallAtEnd(p2);
    p2.setWallAtStart(p1); p2.setWallAtEnd(p3);
    p3.setWallAtStart(p2); p3.setWallAtEnd(p4);
    p4.setWallAtStart(p3); p4.setWallAtEnd(p5);
    p5.setWallAtStart(p4); p5.setWallAtEnd(p1);

    Wall arc = new Wall("wall-arc", 500f, 600f, 800f, 600f, 10f, 250f);
    arc.setArcExtent((float) (Math.PI / 2.0));

    Wall free = new Wall("wall-free", 900f, 0f, 900f, 400f, 20f, 250f);

    Wall t1 = new Wall("wall-t1", 0f, 800f, 600f, 800f, 10f, 250f);
    Wall t2 = new Wall("wall-t2", 300f, 800f, 300f, 1100f, 10f, 250f);
    t2.setWallAtStart(t1);

    Wall a1 = new Wall("wall-a1", 1000f, 800f, 1400f, 800f, 15f, 250f);
    Wall a2 = new Wall("wall-a2", 1400f, 800f, 1000f, 850f, 15f, 250f);
    a1.setWallAtEnd(a2);
    a2.setWallAtStart(a1);

    home.addWall(p1);
    home.addWall(p2);
    home.addWall(p3);
    home.addWall(p4);
    home.addWall(p5);
    home.addWall(arc);
    home.addWall(free);
    home.addWall(t1);
    home.addWall(t2);
    home.addWall(a1);
    home.addWall(a2);

    return home;
  }

  private static List<Wall> addRectangleWalls(Home home, Level level) {
    Wall w1 = new Wall(0f, 0f, 400f, 0f, 10f, 250f);
    Wall w2 = new Wall(400f, 0f, 400f, 300f, 10f, 250f);
    Wall w3 = new Wall(400f, 300f, 0f, 300f, 10f, 250f);
    Wall w4 = new Wall(0f, 300f, 0f, 0f, 10f, 250f);

    w1.setWallAtStart(w4);
    w1.setWallAtEnd(w2);
    w2.setWallAtStart(w1);
    w2.setWallAtEnd(w3);
    w3.setWallAtStart(w2);
    w3.setWallAtEnd(w4);
    w4.setWallAtStart(w3);
    w4.setWallAtEnd(w1);

    List<Wall> walls = new ArrayList<Wall>(4);
    walls.add(w1);
    walls.add(w2);
    walls.add(w3);
    walls.add(w4);
    for (Wall w : walls) {
      home.addWall(w);
      if (level != null) {
        w.setLevel(level);
      }
    }
    return walls;
  }

  private static Home buildF1(String name) {
    Home home = new Home(250f);
    home.setName(name);
    addRectangleWalls(home, null);
    Room salon = new Room(new float[][] {
        {0f, 0f},
        {400f, 0f},
        {400f, 300f},
        {0f, 300f}
    });
    salon.setName("Salon");
    home.addRoom(salon);
    return home;
  }

  private static void addF2Furniture(Home home, Content cubeContent) {
    CatalogPieceOfFurniture tableCatalog = new CatalogPieceOfFurniture(
        null, "Table", null, null, cubeContent,
        120f, 80f, 75f, 0f, true,
        IDENTITY_ROTATION, null, true, (BigDecimal) null, (BigDecimal) null);
    HomePieceOfFurniture table = new HomePieceOfFurniture(tableCatalog);
    table.setX(200f);
    table.setY(150f);
    home.addPieceOfFurniture(table);

    CatalogPieceOfFurniture armoireCatalog = new CatalogPieceOfFurniture(
        null, "Armoire", null, null, cubeContent,
        100f, 60f, 200f, 0f, true,
        IDENTITY_ROTATION, null, true, (BigDecimal) null, (BigDecimal) null);
    HomePieceOfFurniture armoire = new HomePieceOfFurniture(armoireCatalog);
    armoire.setX(60f);
    armoire.setY(40f);
    armoire.setAngle((float) Math.toRadians(90.0));
    home.addPieceOfFurniture(armoire);

    CatalogDoorOrWindow doorCatalog = new CatalogDoorOrWindow(
        null, "Porte", null, null, cubeContent,
        90f, 10f, 210f, 0f, true,
        1f, 0f, new Sash[0],
        IDENTITY_ROTATION, null, true, (BigDecimal) null, (BigDecimal) null);
    HomeDoorOrWindow door = new HomeDoorOrWindow(doorCatalog);
    door.setX(200f);
    door.setY(300f);
    door.setBoundToWall(true);
    home.addPieceOfFurniture(door);
  }

  private static Home buildF3() {
    Home home = new Home(250f);
    home.setName("f3");

    Level rdc = new Level("RDC", 0f, 12f, 250f);
    Level etage = new Level("Etage", 262f, 12f, 250f);
    home.addLevel(rdc);
    home.addLevel(etage);
    home.setSelectedLevel(rdc);

    List<Wall> rdcWalls = addRectangleWalls(home, rdc);
    addRectangleWalls(home, etage);

    Baseboard baseboard = Baseboard.getInstance(1f, 8f, 0xFFFFFF, null);
    rdcWalls.get(0).setLeftSideBaseboard(baseboard);

    Label label = new Label("Cuisine", 200f, 150f);
    home.addLabel(label);
    label.setLevel(rdc);

    DimensionLine dim = new DimensionLine(0f, 0f, 400f, 0f, -30f);
    home.addDimensionLine(dim);
    dim.setLevel(rdc);

    return home;
  }

  private static File createTempCubeZip() throws IOException {
    File zipFile = File.createTempFile("oracle-cube-", ".zip");
    zipFile.deleteOnExit();

    String obj =
        "mtllib cube.mtl\n"
        + "o Cube\n"
        + "v -0.5 0.0 -0.5\n"
        + "v  0.5 0.0 -0.5\n"
        + "v  0.5 0.0  0.5\n"
        + "v -0.5 0.0  0.5\n"
        + "v -0.5 1.0 -0.5\n"
        + "v  0.5 1.0 -0.5\n"
        + "v  0.5 1.0  0.5\n"
        + "v -0.5 1.0  0.5\n"
        + "usemtl CubeMat\n"
        + "f 1 2 3 4\n"
        + "f 5 8 7 6\n"
        + "f 1 5 6 2\n"
        + "f 2 6 7 3\n"
        + "f 3 7 8 4\n"
        + "f 4 8 5 1\n";

    String mtl =
        "newmtl CubeMat\n"
        + "Kd 0.8 0.6 0.4\n"
        + "Ka 0.2 0.2 0.2\n"
        + "d 1.0\n";

    try (ZipOutputStream zos = new ZipOutputStream(new FileOutputStream(zipFile))) {
      zos.putNextEntry(new ZipEntry("cube.obj"));
      zos.write(obj.getBytes(StandardCharsets.UTF_8));
      zos.closeEntry();

      zos.putNextEntry(new ZipEntry("cube.mtl"));
      zos.write(mtl.getBytes(StandardCharsets.UTF_8));
      zos.closeEntry();
    }
    return zipFile;
  }

  private static void flattenFurniture(List<HomePieceOfFurniture> source, List<HomePieceOfFurniture> out) {
    for (HomePieceOfFurniture piece : source) {
      if (piece instanceof HomeFurnitureGroup) {
        flattenFurniture(((HomeFurnitureGroup) piece).getFurniture(), out);
      } else {
        out.add(piece);
      }
    }
  }

  private static String buildSummaryJson(Home home, boolean damaged) {
    List<HomePieceOfFurniture> flatFurniture = new ArrayList<HomePieceOfFurniture>();
    flattenFurniture(home.getFurniture(), flatFurniture);

    int doorsOrWindowsCount = 0;
    for (HomePieceOfFurniture piece : flatFurniture) {
      if (piece.isDoorOrWindow()) {
        doorsOrWindowsCount++;
      }
    }

    StringBuilder sb = new StringBuilder();
    sb.append("{");
    sb.append("\"ok\":true");
    sb.append(",\"damaged\":").append(damaged);
    sb.append(",\"name\":").append(jsonString(home.getName()));
    sb.append(",\"version\":").append(home.getVersion());
    sb.append(",\"levels\":").append(home.getLevels().size());
    sb.append(",\"walls\":").append(home.getWalls().size());
    sb.append(",\"rooms\":").append(home.getRooms().size());
    sb.append(",\"furniture\":").append(flatFurniture.size());
    sb.append(",\"doorsOrWindows\":").append(doorsOrWindowsCount);
    sb.append(",\"labels\":").append(home.getLabels().size());
    sb.append(",\"dimensionLines\":").append(home.getDimensionLines().size());
    sb.append(",\"polylines\":").append(home.getPolylines().size());

    sb.append(",\"wallsDetail\":[");
    boolean first = true;
    for (Wall w : home.getWalls()) {
      if (!first) sb.append(",");
      first = false;
      sb.append("{");
      sb.append("\"xStart\":").append(jsonFloat(w.getXStart()));
      sb.append(",\"yStart\":").append(jsonFloat(w.getYStart()));
      sb.append(",\"xEnd\":").append(jsonFloat(w.getXEnd()));
      sb.append(",\"yEnd\":").append(jsonFloat(w.getYEnd()));
      sb.append(",\"thickness\":").append(jsonFloat(w.getThickness()));
      sb.append(",\"height\":").append(w.getHeight() != null ? jsonFloat(w.getHeight()) : "null");
      sb.append(",\"level\":").append(jsonString(w.getLevel() != null ? w.getLevel().getName() : null));
      sb.append("}");
    }
    sb.append("]");

    sb.append(",\"roomsDetail\":[");
    first = true;
    for (Room r : home.getRooms()) {
      if (!first) sb.append(",");
      first = false;
      sb.append("{");
      sb.append("\"name\":").append(jsonString(r.getName()));
      sb.append(",\"points\":[");
      float[][] pts = r.getPoints();
      for (int i = 0; i < pts.length; i++) {
        if (i > 0) sb.append(",");
        sb.append("[").append(jsonFloat(pts[i][0])).append(",").append(jsonFloat(pts[i][1])).append("]");
      }
      sb.append("]");
      sb.append("}");
    }
    sb.append("]");

    sb.append(",\"furnitureDetail\":[");
    first = true;
    for (HomePieceOfFurniture p : flatFurniture) {
      if (!first) sb.append(",");
      first = false;
      sb.append("{");
      sb.append("\"name\":").append(jsonString(p.getName()));
      sb.append(",\"x\":").append(jsonFloat(p.getX()));
      sb.append(",\"y\":").append(jsonFloat(p.getY()));
      sb.append(",\"elevation\":").append(jsonFloat(p.getElevation()));
      sb.append(",\"width\":").append(jsonFloat(p.getWidth()));
      sb.append(",\"depth\":").append(jsonFloat(p.getDepth()));
      sb.append(",\"height\":").append(jsonFloat(p.getHeight()));
      sb.append(",\"angle\":").append(jsonFloat(p.getAngle()));
      sb.append(",\"doorOrWindow\":").append(p.isDoorOrWindow());
      sb.append("}");
    }
    sb.append("]");

    sb.append(",\"backgroundImage\":").append(backgroundJson(home.getBackgroundImage()));
    sb.append(",\"levelBackgroundImages\":[");
    for (int i = 0; i < home.getLevels().size(); i++) {
      sb.append(i == 0 ? "" : ",").append(backgroundJson(home.getLevels().get(i).getBackgroundImage()));
    }
    sb.append("]");

    sb.append("}");
    return sb.toString();
  }

  private static String backgroundJson(com.eteks.sweethome3d.model.BackgroundImage b) {
    if (b == null) {
      return "null";
    }
    int imageBytes = -1;
    try (java.io.InputStream in = b.getImage().openStream()) {
      imageBytes = in.readAllBytes().length;
    } catch (IOException ex) {
      imageBytes = -1;
    }
    return "{\"scaleDistance\":" + jsonFloat(b.getScaleDistance())
        + ",\"xStart\":" + jsonFloat(b.getScaleDistanceXStart()) + ",\"yStart\":" + jsonFloat(b.getScaleDistanceYStart())
        + ",\"xEnd\":" + jsonFloat(b.getScaleDistanceXEnd()) + ",\"yEnd\":" + jsonFloat(b.getScaleDistanceYEnd())
        + ",\"xOrigin\":" + jsonFloat(b.getXOrigin()) + ",\"yOrigin\":" + jsonFloat(b.getYOrigin())
        + ",\"visible\":" + b.isVisible() + ",\"imageBytes\":" + imageBytes + "}";
  }

  private static String jsonFloat(float v) {
    if (Float.isNaN(v) || Float.isInfinite(v)) {
      return "null";
    }
    return Float.toString(v);
  }

  private static String jsonString(String s) {
    if (s == null) {
      return "null";
    }
    StringBuilder sb = new StringBuilder(s.length() + 2);
    sb.append('"');
    for (int i = 0; i < s.length(); i++) {
      char c = s.charAt(i);
      switch (c) {
        case '"': sb.append("\\\""); break;
        case '\\': sb.append("\\\\"); break;
        case '\b': sb.append("\\b"); break;
        case '\f': sb.append("\\f"); break;
        case '\n': sb.append("\\n"); break;
        case '\r': sb.append("\\r"); break;
        case '\t': sb.append("\\t"); break;
        default:
          if (c < 0x20) {
            sb.append(String.format("\\u%04x", (int) c));
          } else {
            sb.append(c);
          }
      }
    }
    sb.append('"');
    return sb.toString();
  }

  private static String errorMessage(Throwable t) {
    String msg = t.getMessage();
    if (msg == null || msg.isEmpty()) {
      return t.getClass().getName();
    }
    return t.getClass().getSimpleName() + ": " + msg;
  }

  private static void printErrorAndExit(String msg) {
    System.out.println("{\"ok\":false,\"error\":" + jsonString(msg) + "}");
    System.exit(2);
  }
}
