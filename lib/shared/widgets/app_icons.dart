import 'package:flutter/widgets.dart' show IconData;

/// 页面操作图标。每个码点对应图标源文件中的同名路径。
class AppIcons {
  AppIcons._();

  static const _family = 'ReaderIcons';

  // 书架、阅读与收藏
  static const IconData library = IconData(0xe000, fontFamily: _family);
  static const IconData libraryFill = IconData(0xe001, fontFamily: _family);
  static const IconData book = IconData(0xe002, fontFamily: _family);
  static const IconData bookPlus = IconData(0xe003, fontFamily: _family);
  static const IconData bookOpen = IconData(0xe004, fontFamily: _family);
  static const IconData bookOpenFill = IconData(0xe005, fontFamily: _family);
  static const IconData bookMarked = IconData(0xe006, fontFamily: _family);
  static const IconData bookMarkedFill = IconData(0xe007, fontFamily: _family);
  static const IconData heart = IconData(0xe008, fontFamily: _family);
  static const IconData heartFill = IconData(0xe009, fontFamily: _family);
  static const IconData history = IconData(0xe00a, fontFamily: _family);
  static const IconData historyFill = IconData(0xe00b, fontFamily: _family);
  static const IconData tag = IconData(0xe00c, fontFamily: _family);
  static const IconData person = IconData(0xe00d, fontFamily: _family);
  static const IconData personFill = IconData(0xe06f, fontFamily: _family);
  static const IconData contactRound = IconData(0xe00e, fontFamily: _family);

  // 检索、分组与布局
  static const IconData search = IconData(0xe00f, fontFamily: _family);
  static const IconData searchFill = IconData(0xe010, fontFamily: _family);
  static const IconData filter = IconData(0xe011, fontFamily: _family);
  static const IconData manualOrder = IconData(0xe012, fontFamily: _family);
  static const IconData sortAscending = IconData(0xe013, fontFamily: _family);
  static const IconData sortDescending = IconData(0xe014, fontFamily: _family);
  static const IconData grid = IconData(0xe015, fontFamily: _family);
  static const IconData compactGrid = IconData(0xe016, fontFamily: _family);
  static const IconData list = IconData(0xe017, fontFamily: _family);
  static const IconData masonry = IconData(0xe018, fontFamily: _family);
  static const IconData layers = IconData(0xe019, fontFamily: _family);
  static const IconData folder = IconData(0xe01a, fontFamily: _family);
  static const IconData folderFill = IconData(0xe01b, fontFamily: _family);
  static const IconData folderPlus = IconData(0xe01c, fontFamily: _family);
  static const IconData folderOpen = IconData(0xe01d, fontFamily: _family);
  static const IconData folderTree = IconData(0xe01e, fontFamily: _family);
  static const IconData folderX = IconData(0xe01f, fontFamily: _family);

  // 播放与导航
  static const IconData play = IconData(0xe020, fontFamily: _family);
  static const IconData playFill = IconData(0xe021, fontFamily: _family);
  static const IconData pause = IconData(0xe022, fontFamily: _family);
  static const IconData playCircle = IconData(0xe023, fontFamily: _family);
  static const IconData pauseCircle = IconData(0xe024, fontFamily: _family);
  static const IconData stopCircle = IconData(0xe025, fontFamily: _family);
  static const IconData skipBack = IconData(0xe026, fontFamily: _family);
  static const IconData skipForward = IconData(0xe027, fontFamily: _family);
  static const IconData chevronRight = IconData(0xe028, fontFamily: _family);
  static const IconData chevronLeft = IconData(0xe029, fontFamily: _family);
  static const IconData chevronDown = IconData(0xe02a, fontFamily: _family);
  static const IconData chevronUp = IconData(0xe02b, fontFamily: _family);
  static const IconData arrowUp = IconData(0xe02c, fontFamily: _family);
  static const IconData arrowDown = IconData(0xe02d, fontFamily: _family);
  static const IconData arrowLeft = IconData(0xe02e, fontFamily: _family);
  static const IconData arrowRight = IconData(0xe02f, fontFamily: _family);
  static const IconData arrowLeftRight = IconData(0xe030, fontFamily: _family);
  static const IconData arrowUpDown = IconData(0xe031, fontFamily: _family);

  // 页面与图片
  static const IconData pageColors = IconData(0xe032, fontFamily: _family);
  static const IconData pageText = IconData(0xe033, fontFamily: _family);
  static const IconData crop = IconData(0xe034, fontFamily: _family);
  static const IconData hand = IconData(0xe035, fontFamily: _family);
  static const IconData image = IconData(0xe036, fontFamily: _family);
  static const IconData imageOff = IconData(0xe037, fontFamily: _family);
  static const IconData maximize = IconData(0xe038, fontFamily: _family);
  static const IconData rotateCw = IconData(0xe039, fontFamily: _family);
  static const IconData rectangleVertical = IconData(
    0xe03a,
    fontFamily: _family,
  );
  static const IconData rectangleHorizontal = IconData(
    0xe03b,
    fontFamily: _family,
  );
  static const IconData sparkles = IconData(0xe03c, fontFamily: _family);

  // 工具栏与通用操作
  static const IconData settings = IconData(0xe03d, fontFamily: _family);
  static const IconData settingsFill = IconData(0xe03e, fontFamily: _family);
  static const IconData sliders = IconData(0xe03f, fontFamily: _family);
  static const IconData sun = IconData(0xe040, fontFamily: _family);
  static const IconData moon = IconData(0xe041, fontFamily: _family);
  static const IconData plus = IconData(0xe042, fontFamily: _family);
  static const IconData minus = IconData(0xe043, fontFamily: _family);
  static const IconData close = IconData(0xe044, fontFamily: _family);
  static const IconData circleClose = IconData(0xe045, fontFamily: _family);
  static const IconData check = IconData(0xe046, fontFamily: _family);
  static const IconData more = IconData(0xe047, fontFamily: _family);
  static const IconData refresh = IconData(0xe048, fontFamily: _family);
  static const IconData edit = IconData(0xe049, fontFamily: _family);
  static const IconData editSquare = IconData(0xe04a, fontFamily: _family);
  static const IconData copy = IconData(0xe04b, fontFamily: _family);
  static const IconData share = IconData(0xe04c, fontFamily: _family);
  static const IconData trash = IconData(0xe04d, fontFamily: _family);
  static const IconData selectAll = IconData(0xe04e, fontFamily: _family);
  static const IconData deselect = IconData(0xe04f, fontFamily: _family);

  // 设备、隐私与同步
  static const IconData wifi = IconData(0xe050, fontFamily: _family);
  static const IconData wifiOff = IconData(0xe051, fontFamily: _family);
  static const IconData devices = IconData(0xe052, fontFamily: _family);
  static const IconData monitor = IconData(0xe053, fontFamily: _family);
  static const IconData monitorOff = IconData(0xe054, fontFamily: _family);
  static const IconData laptop = IconData(0xe055, fontFamily: _family);
  static const IconData smartphone = IconData(0xe056, fontFamily: _family);
  static const IconData tablet = IconData(0xe057, fontFamily: _family);
  static const IconData cloud = IconData(0xe058, fontFamily: _family);
  static const IconData cloudCheck = IconData(0xe059, fontFamily: _family);
  static const IconData download = IconData(0xe05a, fontFamily: _family);
  static const IconData upload = IconData(0xe05b, fontFamily: _family);
  static const IconData sync = IconData(0xe05c, fontFamily: _family);
  static const IconData merge = IconData(0xe05d, fontFamily: _family);
  static const IconData link = IconData(0xe05e, fontFamily: _family);
  static const IconData linkSimple = IconData(0xe05f, fontFamily: _family);
  static const IconData unlink = IconData(0xe060, fontFamily: _family);
  static const IconData lock = IconData(0xe061, fontFamily: _family);
  static const IconData lockFill = IconData(0xe062, fontFamily: _family);
  static const IconData unlock = IconData(0xe063, fontFamily: _family);
  static const IconData key = IconData(0xe064, fontFamily: _family);
  static const IconData eye = IconData(0xe065, fontFamily: _family);
  static const IconData eyeOff = IconData(0xe066, fontFamily: _family);

  // 反馈与空状态
  static const IconData info = IconData(0xe067, fontFamily: _family);
  static const IconData infoFill = IconData(0xe068, fontFamily: _family);
  static const IconData circleAlert = IconData(0xe069, fontFamily: _family);
  static const IconData circleAlertFill = IconData(0xe06a, fontFamily: _family);
  static const IconData circleCheck = IconData(0xe06b, fontFamily: _family);
  static const IconData circleCheckFill = IconData(0xe06c, fontFamily: _family);
  static const IconData triangleAlert = IconData(0xe06d, fontFamily: _family);
  static const IconData inbox = IconData(0xe06e, fontFamily: _family);

  // 菜单操作，沿用原图标码点并为实心版本分配新码点。
  static const IconData folderOpenFill = IconData(0xe070, fontFamily: _family);
  static const IconData folderPlusFill = IconData(0xe071, fontFamily: _family);
  static const IconData folderTreeFill = IconData(0xe072, fontFamily: _family);
  static const IconData editFill = IconData(0xe073, fontFamily: _family);
  static const IconData trashFill = IconData(0xe074, fontFamily: _family);
  static const IconData copyFill = IconData(0xe075, fontFamily: _family);
  static const IconData downloadFill = IconData(0xe076, fontFamily: _family);
  static const IconData plusFill = IconData(0xe077, fontFamily: _family);
  static const IconData imageFill = IconData(0xe078, fontFamily: _family);
  static const IconData tagFill = IconData(0xe079, fontFamily: _family);
  static const IconData inboxFill = IconData(0xe07a, fontFamily: _family);
  static const IconData shareFill = IconData(0xe07b, fontFamily: _family);
  static const IconData keyFill = IconData(0xe07c, fontFamily: _family);
  static const IconData eyeFill = IconData(0xe07d, fontFamily: _family);
  static const IconData eyeOffFill = IconData(0xe07e, fontFamily: _family);
  static const IconData unlockFill = IconData(0xe07f, fontFamily: _family);
  static const IconData pageColorsFill = IconData(0xe080, fontFamily: _family);
  static const IconData pageTextFill = IconData(0xe081, fontFamily: _family);
  static const IconData selectAllFill = IconData(0xe082, fontFamily: _family);
  static const IconData deselectFill = IconData(0xe083, fontFamily: _family);
  static const IconData pauseFill = IconData(0xe084, fontFamily: _family);
  static const IconData rectangleVerticalFill = IconData(
    0xe085,
    fontFamily: _family,
  );

  static const IconData refreshFill = IconData(0xe088, fontFamily: _family);
  static const IconData arrowUpDownFill = IconData(0xe087, fontFamily: _family);
  static const IconData arrowLeftRightFill = IconData(
    0xe086,
    fontFamily: _family,
  );
  static final menuIcons = Map<IconData, IconData>.unmodifiable({
    library: libraryFill,
    search: searchFill,
    heart: heartFill,
    bookOpen: bookOpenFill,
    bookMarked: bookMarkedFill,
    history: historyFill,
    folder: folderFill,
    lock: lockFill,
    settings: settingsFill,
    play: playFill,
    person: personFill,
    folderOpen: folderOpenFill,
    folderPlus: folderPlusFill,
    folderTree: folderTreeFill,
    edit: editFill,
    trash: trashFill,
    copy: copyFill,
    download: downloadFill,
    plus: plusFill,
    image: imageFill,
    tag: tagFill,
    inbox: inboxFill,
    share: shareFill,
    key: keyFill,
    eye: eyeFill,
    eyeOff: eyeOffFill,
    unlock: unlockFill,
    pageColors: pageColorsFill,
    pageText: pageTextFill,
    selectAll: selectAllFill,
    deselect: deselectFill,
    pause: pauseFill,
    rectangleVertical: rectangleVerticalFill,
    refresh: refreshFill,
    arrowUpDown: arrowUpDownFill,
    arrowLeftRight: arrowLeftRightFill,
  });
}
