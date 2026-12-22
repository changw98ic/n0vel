import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/workspace_codec_utils.dart';
import 'package:novel_writer/domain/chapter_outline_matcher.dart';
import 'package:novel_writer/features/import_export/data/local_file_picker.dart';

import 'test_support/test_registry.dart';

void main() {
  test(
    'reusePlaceholder false appends without renaming placeholder or losing text',
    () async {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      final draft = registry.resolve<AppDraftStore>();
      final project = workspace.createProject(projectName: '占位保护');
      final placeholder = workspace.currentScene;
      expect(placeholder.title, '等待命名');
      await draft.updateTextAndPersist('占位里的正文。');

      workspace.createScene('新章节', reusePlaceholder: false);

      expect(workspace.scenes, hasLength(2));
      expect(workspace.scenes.first.id, placeholder.id);
      expect(workspace.scenes.first.title, '等待命名');
      expect(workspace.currentScene.id, isNot(placeholder.id));
      expect(workspace.currentScene.title, '新章节');
      expect(
        await draft.readTextForScope('${project.id}::${placeholder.id}'),
        '占位里的正文。',
      );
      expect(
        await draft.readTextForScope(
          '${project.id}::${workspace.currentScene.id}',
        ),
        isEmpty,
      );
    },
  );

  test('reusePlaceholder true renames the placeholder in place', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '占位复用');
    final placeholder = workspace.currentScene;

    workspace.createScene('第 4 章 新章');

    expect(workspace.scenes, hasLength(1));
    expect(workspace.currentScene.id, placeholder.id);
    expect(workspace.currentScene.title, '第 4 章 新章');
    expect(workspace.currentScene.chapterLabel, '第 4 章 / 场景 01');
  });

  test('createSceneInProject respects reusePlaceholder', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    final first = workspace.createProject(projectName: '项目占位');
    final placeholder = workspace.currentScene;
    workspace.createProject(projectName: '其他项目');

    workspace.createSceneInProject(first.id, '第4章 追加', reusePlaceholder: false);
    workspace.selectProject(first.id);
    expect(workspace.scenes, hasLength(2));
    expect(workspace.scenes.first.id, placeholder.id);
    expect(workspace.scenes.first.title, '等待命名');
    expect(workspace.scenes.last.title, '第4章 追加');
    expect(workspace.scenes.last.chapterLabel, '第 4 章 / 场景 01');

    final reuseProject = workspace.createProject(projectName: '项目复用');
    final reusePlaceholder = workspace.currentScene;
    workspace.createSceneInProject(reuseProject.id, '第5章 改名');
    expect(workspace.scenes, hasLength(1));
    expect(workspace.currentScene.id, reusePlaceholder.id);
    expect(workspace.currentScene.title, '第5章 改名');
    expect(workspace.currentScene.chapterLabel, '第 5 章 / 场景 01');
  });

  test('chapter labels derive explicit numbers and continue per volume', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    expect(SceneLocationParts.fromLabel('第七十一章 雨夜').chapterNumber, 71);
    expect(SceneLocationParts.fromLabel('第一章 对白').chapterNumber, 1);
    expect(SceneLocationParts.fromLabel('第一百零二章 对白').chapterNumber, 102);
    expect(SceneLocationParts.fromLabel('第3节 码头').chapterNumber, 3);
    expect(sceneChapterNumberFromTitle('Chapter 4 - 灯塔'), 4);
    expect(sceneChapterNumberFromTitle('第三节 码头'), 3);

    workspace.createProject(projectName: '分卷编号');
    workspace.createScene(
      '第1章 起点',
      chapterLabel: '第 1 章',
      volumeTitle: '第一卷 海港',
    );
    workspace.createScene('第2章 出发', volumeTitle: '第一卷 海港');
    expect(workspace.currentScene.chapterLabel, '第 2 章 / 场景 01');
    workspace.createScene('第5章 远航', volumeTitle: '第二卷 故乡');
    expect(workspace.currentScene.chapterLabel, '第 5 章 / 场景 01');
    workspace.createScene('未编号海港章', volumeTitle: '第一卷 海港');
    expect(workspace.currentScene.chapterLabel, '第 3 章 / 场景 01');
    workspace.createScene('未编号故乡章', volumeTitle: '第二卷 故乡');
    expect(workspace.currentScene.chapterLabel, '第 6 章 / 场景 01');
    workspace.createScene('未编号未分卷章', volumeTitle: '');
    expect(workspace.currentScene.chapterLabel, '第 1 章 / 场景 01');
    expect(
      nextSceneChapterLabel(workspace.scenes, volumeTitle: '第一卷 海港'),
      '第 4 章 / 场景 01',
    );
  });

  test('chapter label uses outline chapter number when title omits it', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '细纲编号');
    final outline = _addOutline(
      workspace,
      title: '第71章 算不出133的计算器',
      body: '计算器失灵。',
      groupPath: '第3卷 七号坏批',
    );

    workspace.createScene('算不出133的计算器');

    final scene = workspace.currentScene;
    expect(scene.volumeTitle, '第3卷 七号坏批');
    expect(scene.chapterLabel, '第 71 章 / 场景 01');
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), outline.id);
  });

  test(
    'volume parsing avoids over-splitting and normalizes equivalent names',
    () {
      expect(looksLikeSceneVolumeTitle('第三卷七号坏批'), isTrue);
      final combined = splitSceneVolumeFromChapterLabel('第三卷七号坏批 · 第3章');
      expect(combined.volumeTitle, '第三卷七号坏批');
      expect(combined.chapterLabel, '第3章');
      for (final raw in ['第一卷 的雨夜 · 上', '卷三 · 序', '第3章 · 家书']) {
        final split = splitSceneVolumeFromChapterLabel(raw);
        expect(split.volumeTitle, isEmpty);
        expect(split.chapterLabel, raw);
      }
      expect(sceneVolumeKey('第3卷 七号坏批'), sceneVolumeKey('第三卷 七号坏批'));
      expect(sceneVolumeKey('第 3 卷　七号坏批'), sceneVolumeKey('第三卷 七号坏批'));
      expect(sceneVolumeKey('Volume IV'), sceneVolumeKey('第四卷'));

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '分卷归并');
      workspace.createScene(
        '第1章 起点',
        chapterLabel: '第 1 章',
        volumeTitle: '第3卷 七号坏批',
      );
      _addOutline(
        workspace,
        title: '第2章 下一章',
        body: '下一章内容。',
        groupPath: '第三卷 七号坏批',
      );
      workspace.createScene('第2章 下一章', volumeTitle: '第三卷 七号坏批');
      expect(workspace.availableVolumeTitles, ['第3卷 七号坏批']);
    },
  );

  test(
    'SceneRecord.fromJson keeps volume and chapter label fields separate',
    () {
      final scene = SceneRecord.fromJson({
        'id': 'scene-canonical',
        'chapterLabel': '第3章 / 场景 02',
        'volumeTitle': '第二卷 故乡',
        'title': '家书',
        'summary': '',
        'writingStatus': 'drafting',
      });
      expect(scene.chapterLabel, '第3章 / 场景 02');
      expect(scene.displayChapterLabel, '第3章 / 场景 02');
      expect(scene.volumeTitle, '第二卷 故乡');
      expect(scene.chapterOnlyLabel, '第二卷 故乡 · 第3章');

      final unscoped = SceneRecord.fromJson({
        'id': 'scene-unscoped',
        'chapterLabel': '第一卷 的雨夜 · 上',
        'title': '雨夜',
        'summary': '',
        'writingStatus': 'drafting',
      });
      expect(unscoped.chapterLabel, '第一卷 的雨夜 · 上');
      expect(unscoped.volumeTitle, isEmpty);
    },
  );

  test(
    'location edits retain scene suffix and parse volume recent locations',
    () {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '位置编辑');
      workspace.createScene(
        '第3章 家书',
        chapterLabel: '第 3 章 / 场景 02',
        volumeTitle: '第一卷 海港',
      );

      workspace.updateCurrentSceneLocation(
        chapterLabel: '第 4 章',
        volumeTitle: '第三卷 七号坏批',
      );
      var scene = workspace.currentScene;
      expect(scene.chapterLabel, '第 4 章 / 场景 02');
      expect(scene.volumeTitle, '第三卷 七号坏批');
      expect(
        workspace.currentProject.recentLocation,
        '第三卷 七号坏批 · 第 4 章 / 场景 02 · 第3章 家书',
      );
      expect(
        chapterLabelFromRecentLocation(workspace.currentProject.recentLocation),
        '第 4 章 / 场景 02',
      );

      workspace.updateCurrentSceneLocation(
        chapterLabel: '第三卷 七号坏批 · 第 5 章',
        volumeTitle: '第一卷 海港',
      );
      scene = workspace.currentScene;
      expect(scene.chapterLabel, '第 5 章 / 场景 02');
      expect(scene.volumeTitle, '第三卷 七号坏批');

      workspace.updateCurrentSceneLocation(
        chapterLabel: '第 6 章 / 场景 07',
        volumeTitle: '',
      );
      scene = workspace.currentScene;
      expect(scene.chapterLabel, '第 6 章 / 场景 07');
      expect(scene.volumeTitle, isEmpty);

      expect(
        chapterLabelFromRecentLocation(
          '第三卷 七号坏批 · 第 71 章 / 场景 01 · 算不出133的计算器',
        ),
        '第 71 章 / 场景 01',
      );
      expect(
        chapterLabelFromRecentLocation('第 3 章 / 场景 02 · 家书'),
        '第 3 章 / 场景 02',
      );
      expect(chapterLabelFromRecentLocation(''), '第 1 章 / 场景 01');
      expect(
        chapterLabelFromRecentLocation('第 1 卷 / 场景 12 · 仓库夜谈'),
        '第 1 卷 / 场景 12',
      );
      expect(
        chapterLabelFromRecentLocation('第一卷 · 雾港 · 第 1 章 / 场景 01 · 雾港夜雨'),
        '第 1 章 / 场景 01',
      );
      expect(
        chapterLabelFromRecentLocation('第一卷 · 雾港 · 第 4 章 / 场景 02 · 第3章 家书'),
        '第 4 章 / 场景 02',
      );
      expect(chapterLabelFromRecentLocation('第一卷 · 雾港 · 第 2 章'), '第 2 章');
    },
  );

  test(
    'outline candidates return unique matches or stable highest-score ties',
    () {
      const tieA = WorldNodeRecord(
        id: 'a',
        title: '第1章',
        type: '细纲',
        summary: '甲',
      );
      const tieB = WorldNodeRecord(
        id: 'b',
        title: '第一章',
        type: '细纲',
        summary: '乙',
      );
      const exact = WorldNodeRecord(
        id: 'exact',
        title: '第一章 归航',
        type: '细纲',
        summary: '丙',
      );
      expect(
        matchDetailedOutlineCandidates(
          title: '第一章 归航',
          worldNodes: const [tieA, tieB],
        ).map((match) => match.nodeId).toList(),
        ['a', 'b'],
      );
      expect(
        matchDetailedOutlineTitle(
          title: '第一章 归航',
          worldNodes: const [tieA, tieB],
        ),
        isNull,
      );
      expect(
        matchDetailedOutlineCandidates(
          title: '第一章 归航',
          worldNodes: const [tieA, exact, tieB],
        ).map((match) => match.nodeId).toList(),
        ['exact'],
      );
      expect(
        matchDetailedOutlineTitle(
          title: '第一章 归航',
          worldNodes: const [tieA, exact, tieB],
        )?.nodeId,
        'exact',
      );
      expect(
        matchDetailedOutlineCandidates(
          title: '不存在的章节',
          worldNodes: const [tieA, exact],
        ),
        isEmpty,
      );
      expect(
        matchDetailedOutlineTitle(title: '  ', worldNodes: const [tieA]),
        isNull,
      );

      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '候选细纲');
      _addOutline(workspace, title: '第1章', body: '甲', groupPath: '');
      _addOutline(workspace, title: '第一章', body: '乙', groupPath: '');
      final unique = _addOutline(
        workspace,
        title: '第8章 独行',
        body: '丙',
        groupPath: '第一卷 海港',
      );

      expect(workspace.matchOutlineCandidatesForTitle('第一章 归航').length, 2);
      final uniqueCandidates = workspace.matchOutlineCandidatesForTitle(
        '第八章 独行',
      );
      expect(uniqueCandidates, hasLength(1));
      expect(uniqueCandidates.single.nodeId, unique.id);
      expect(uniqueCandidates.single.volumeTitle, '第一卷 海港');

      workspace.createScene('第一章 归航', matchOutline: true);
      final scene = workspace.currentScene;
      expect(workspace.pinnedOutlineNodeIdForScene(scene.id), isNull);
      expect(
        workspace.worldNodes.where(
          (node) => node.linkedSceneIds.contains(scene.id),
        ),
        isEmpty,
      );
    },
  );

  test('location conflict checks normalized volume and label', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '位置冲突');
    workspace.createScene(
      '第1章 起点',
      chapterLabel: '第 1 章 / 场景 01',
      volumeTitle: '第3卷 七号坏批',
    );
    final first = workspace.currentScene;
    workspace.createScene(
      '第2章 归航',
      chapterLabel: '第 2 章 / 场景 02',
      volumeTitle: '第3卷 七号坏批',
    );
    final second = workspace.currentScene;

    final conflict = workspace.findSceneLocationConflict(
      sceneId: second.id,
      chapterLabel: '第一章 / 场景 1',
      volumeTitle: '第三卷 七号坏批',
    );
    expect(conflict, isNotNull);
    expect(conflict, contains('冲突'));
    expect(conflict, contains('已存在'));
    expect(
      workspace.findSceneLocationConflict(
        sceneId: second.id,
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第二卷 故乡',
      ),
      isNull,
    );
    expect(
      workspace.findSceneLocationConflict(
        sceneId: second.id,
        chapterLabel: '第 1 章 / 场景 03',
        volumeTitle: '第三卷 七号坏批',
      ),
      isNull,
    );
    expect(
      workspace.findSceneLocationConflict(
        sceneId: first.id,
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第3卷 七号坏批',
      ),
      isNull,
    );
    expect(
      workspace.findSceneLocationConflict(
        sceneId: second.id,
        chapterLabel: '第三卷 七号坏批 · 第 1 章 / 场景 01',
        volumeTitle: '',
      ),
      isNotNull,
    );

    workspace.createScene(
      '第9章 甲',
      chapterLabel: '第 9 章 / 场景 09',
      volumeTitle: '第一卷 海港',
    );
    workspace.createScene(
      '第9章 乙',
      chapterLabel: '第 9 章 / 场景 09',
      volumeTitle: '第一卷 海港',
    );
    final duplicate = workspace.currentScene;
    expect(
      workspace.findSceneLocationConflict(
        sceneId: duplicate.id,
        chapterLabel: '第 9 章 / 场景 09',
        volumeTitle: '第一卷 海港',
      ),
      isNotNull,
    );
  });

  test('outline association cleanup clears stale links and pins', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '细纲关联清理');
    final outlineA = _addOutline(
      workspace,
      title: '第1章 归航',
      body: '甲内容。',
      groupPath: '第一卷 海港',
    );
    final outlineB = _addOutline(
      workspace,
      title: '第2章 启程',
      body: '乙内容。',
      groupPath: '第一卷 海港',
    );

    workspace.createScene('第1章 归航');
    var scene = workspace.currentScene;
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), outlineA.id);
    expect(
      _nodeById(workspace, outlineA.id).linkedSceneIds,
      contains(scene.id),
    );
    expect(
      _nodeById(workspace, outlineB.id).linkedSceneIds,
      isNot(contains(scene.id)),
    );

    workspace.renameCurrentScene('等待命名');
    workspace.createScene('第2章 启程');
    scene = workspace.currentScene;
    expect(workspace.scenes, hasLength(1));
    expect(
      _nodeById(workspace, outlineA.id).linkedSceneIds,
      isNot(contains(scene.id)),
    );
    expect(
      _nodeById(workspace, outlineB.id).linkedSceneIds,
      contains(scene.id),
    );
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), outlineB.id);

    workspace.renameCurrentScene('等待命名');
    workspace.createScene('第3章 取消关联', matchOutline: false);
    scene = workspace.currentScene;
    expect(workspace.scenes, hasLength(1));
    expect(
      _nodeById(workspace, outlineB.id).linkedSceneIds,
      isNot(contains(scene.id)),
    );
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), isNull);
  });

  test('manual outline selection links pins and writes outline data', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '手选细纲');
    final outlineA = _addOutline(
      workspace,
      title: '第1章 双生',
      body: '甲内容。',
      groupPath: '第一卷 海港',
    );
    final outlineB = _addOutline(
      workspace,
      title: '第1章 双生',
      body: '乙内容。',
      groupPath: '第二卷 故乡',
    );
    expect(workspace.matchOutlineCandidatesForTitle('第1章 双生').length, 2);
    final byId = detailedOutlineMatchForNodeId(
      nodeId: outlineB.id,
      worldNodes: workspace.worldNodes,
    );
    expect(byId?.nodeId, outlineB.id);
    expect(byId?.title, '第1章 双生');
    expect(byId?.body, '乙内容。');
    expect(byId?.groupPath, '第二卷 故乡');
    expect(byId?.volumeTitle, '第二卷 故乡');
    expect(
      detailedOutlineMatchForNodeId(
        nodeId: '',
        worldNodes: workspace.worldNodes,
      ),
      isNull,
    );
    final nonOutline = workspace.createWorldNode()!;
    workspace.updateWorldNode(
      nodeId: nonOutline.id,
      title: '第2章 人物',
      type: '人物',
    );
    expect(
      detailedOutlineMatchForNodeId(
        nodeId: nonOutline.id,
        worldNodes: workspace.worldNodes,
      ),
      isNull,
    );

    workspace.createScene('第1章 双生', outlineNodeId: outlineB.id);
    final scene = workspace.currentScene;
    expect(workspace.scenes, hasLength(1));
    expect(scene.chapterLabel, '第 1 章 / 场景 01');
    expect(scene.volumeTitle, '第二卷 故乡');
    expect(scene.summary, '乙内容。');
    expect(workspace.pinnedOutlineNodeIdForScene(scene.id), outlineB.id);
    expect(
      _nodeById(workspace, outlineB.id).linkedSceneIds,
      contains(scene.id),
    );
    expect(
      _nodeById(workspace, outlineA.id).linkedSceneIds,
      isNot(contains(scene.id)),
    );

    workspace.renameCurrentScene('等待命名');
    workspace.createScene(
      '第1章 双生',
      outlineNodeId: outlineB.id,
      matchOutline: false,
    );
    final unassociated = workspace.currentScene;
    expect(workspace.scenes, hasLength(1));
    expect(workspace.pinnedOutlineNodeIdForScene(unassociated.id), isNull);
    expect(
      _nodeById(workspace, outlineA.id).linkedSceneIds,
      isNot(contains(unassociated.id)),
    );
    expect(
      _nodeById(workspace, outlineB.id).linkedSceneIds,
      isNot(contains(unassociated.id)),
    );

    workspace.createProject(projectName: '不存在的细纲');
    final fallbackOutline = _addOutline(
      workspace,
      title: '第3章 同名',
      body: '不应使用的内容。',
      groupPath: '第三卷 远端',
    );
    workspace.createScene('第3章 同名', outlineNodeId: 'missing-outline');
    final unmatched = workspace.currentScene;
    expect(workspace.scenes, hasLength(1));
    expect(unmatched.title, '第3章 同名');
    expect(unmatched.chapterLabel, '第 3 章 / 场景 01');
    expect(unmatched.summary, isNot(contains('不应使用')));
    expect(unmatched.volumeTitle, isEmpty);
    expect(workspace.pinnedOutlineNodeIdForScene(unmatched.id), isNull);
    expect(
      _nodeById(workspace, fallbackOutline.id).linkedSceneIds,
      isNot(contains(unmatched.id)),
    );
  });

  test('location conflict uses final edited label with retained suffix', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '编辑冲突后缀');
    workspace.createScene(
      '第1章 起点',
      chapterLabel: '第 1 章 / 场景 01',
      volumeTitle: '第一卷 海港',
    );
    final first = workspace.currentScene;
    workspace.createScene(
      '第2章 八号',
      chapterLabel: '第 2 章 / 场景 08',
      volumeTitle: '第一卷 海港',
    );
    final second = workspace.currentScene;

    expect(
      workspace.findSceneLocationConflict(
        sceneId: second.id,
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷 海港',
      ),
      isNull,
    );
    workspace.updateCurrentSceneLocation(
      chapterLabel: '第 1 章',
      volumeTitle: '第一卷 海港',
    );
    final updated = workspace.currentScene;
    expect(updated.id, second.id);
    expect(updated.chapterLabel, '第 1 章 / 场景 08');
    expect(
      workspace.findSceneLocationConflict(
        sceneId: second.id,
        chapterLabel: '第 1 章 / 场景 08',
        volumeTitle: '第一卷 海港',
      ),
      isNull,
    );

    workspace.createScene(
      '第2章 一号',
      chapterLabel: '第 2 章 / 场景 01',
      volumeTitle: '第一卷 海港',
    );
    final third = workspace.currentScene;
    final conflict = workspace.findSceneLocationConflict(
      sceneId: third.id,
      chapterLabel: '第 1 章',
      volumeTitle: '第1卷 海港',
    );
    expect(conflict, isNotNull);
    expect(conflict, contains('第 1 章 / 场景 01'));
    expect(
      workspace.findSceneLocationConflict(
        sceneId: third.id,
        chapterLabel: '第 1 章 / 场景 02',
        volumeTitle: '第一卷 海港',
      ),
      isNull,
    );
    expect(
      workspace.findSceneLocationConflict(
        sceneId: first.id,
        chapterLabel: '第 1 章',
        volumeTitle: '第一卷 海港',
      ),
      isNull,
    );
  });

  test('new scene conflict matches createScene result for reuse', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '新场景冲突');
    expect(
      workspace.findNewSceneLocationConflict(
        title: '第2章 首章',
        volumeTitle: '第一卷 海港',
        reusePlaceholder: false,
      ),
      isNull,
    );
    workspace.createScene(
      '第2章 首章',
      volumeTitle: '第一卷 海港',
      reusePlaceholder: false,
    );
    final added = workspace.currentScene;
    expect(workspace.scenes, hasLength(2));
    expect(added.chapterLabel, '第 2 章 / 场景 01');
    expect(added.volumeTitle, '第一卷 海港');
    expect(
      workspace.findNewSceneLocationConflict(
        title: '第2章 首章',
        volumeTitle: '第1卷 海港',
        reusePlaceholder: false,
      ),
      isNotNull,
    );

    workspace.createProject(projectName: '占位复用冲突');
    expect(
      workspace.findNewSceneLocationConflict(
        title: '第3章 复用',
        volumeTitle: '第二卷 故乡',
        reusePlaceholder: true,
      ),
      isNull,
    );
    workspace.createScene('第3章 复用', volumeTitle: '第二卷 故乡');
    final reused = workspace.currentScene;
    expect(workspace.scenes, hasLength(1));
    expect(reused.chapterLabel, '第 3 章 / 场景 01');
    expect(reused.volumeTitle, '第二卷 故乡');
    expect(
      workspace.findNewSceneLocationConflict(
        title: '第3章 复用',
        volumeTitle: '第2卷 故乡',
        reusePlaceholder: true,
      ),
      isNotNull,
    );
    expect(
      workspace.findNewSceneLocationConflict(
        title: '第3章 复用',
        volumeTitle: '第2卷 故乡',
        reusePlaceholder: false,
      ),
      isNotNull,
    );
  });

  test('manual outline conflict detection uses selected outline', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '手选细纲冲突');
    final outline = _addOutline(
      workspace,
      title: '第4章 大纲章',
      body: '大纲内容。',
      groupPath: '第三卷 七号坏批',
    );
    workspace.createScene(
      '第4章 大纲章',
      volumeTitle: '第3卷 七号坏批',
      outlineNodeId: outline.id,
      reusePlaceholder: false,
    );
    expect(workspace.currentScene.chapterLabel, '第 4 章 / 场景 01');
    expect(workspace.currentScene.volumeTitle, '第三卷 七号坏批');
    expect(
      workspace.findNewSceneLocationConflict(
        title: '第4章 大纲章',
        volumeTitle: '第3卷 七号坏批',
        outlineNodeId: outline.id,
        reusePlaceholder: false,
      ),
      isNotNull,
    );
    expect(
      workspace.findNewSceneLocationConflict(
        title: '大纲章',
        volumeTitle: '第三卷 七号坏批',
        associateOutline: false,
        outlineNodeId: outline.id,
        reusePlaceholder: false,
      ),
      isNull,
    );
  });

  test('Chinese chapter numerals parse positional and unit forms', () {
    expect(parseSceneChapterNumber('一〇二'), 102);
    expect(parseSceneChapterNumber('二〇二四'), 2024);
    expect(parseSceneChapterNumber('零'), 0);
    expect(parseSceneChapterNumber('十一'), 11);
    expect(parseSceneChapterNumber('一百零五'), 105);
    expect(parseSceneChapterNumber('两千零二十四'), 2024);
    expect(parseSceneChapterNumber('一万二千三百四十五'), 12345);
    expect(SceneLocationParts.fromLabel('第一〇二章').chapterNumber, 102);
    expect(SceneLocationParts.fromLabel('第二〇二四章 / 场景 01').chapterNumber, 2024);
    expect(SceneLocationParts.fromLabel('第零章').chapterNumber, 0);
    expect(sceneChapterNumberFromTitle('第一〇二章 对白'), 102);
    expect(sceneChapterNumberFromTitle('第二〇二四章 未来'), 2024);
    expect(sceneChapterNumberFromTitle('第零章 序'), 0);
    for (final raw in [
      '一〇二',
      '二〇二四',
      '零',
      '十一',
      '一百零五',
      '两千零二十四',
      '一万二千三百四十五',
    ]) {
      expect(parseChineseNumeral(raw), parseSceneChapterNumber(raw));
    }
    expect(parseChineseNumeral('一〇二'), 102);
    expect(parseChineseNumeral('零'), 0);

    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '中文数字章号');
    workspace.createScene('第一〇二章 对白');
    expect(workspace.currentScene.chapterLabel, '第 102 章 / 场景 01');
  });

  test('volume normalization reuses existing readable display names', () {
    final registry = createTestRegistry();
    addTearDown(registry.disposeAll);
    final workspace = registry.resolve<AppWorkspaceStore>();
    workspace.createProject(projectName: '卷名归一');
    workspace.createScene(
      '第1章 起点',
      chapterLabel: '第 1 章',
      volumeTitle: '第三卷 七号坏批',
    );
    expect(workspace.currentScene.volumeTitle, '第三卷 七号坏批');
    workspace.createScene('第2章 出发', volumeTitle: '第3卷 七号坏批');
    expect(workspace.currentScene.volumeTitle, '第三卷 七号坏批');
    expect(workspace.currentScene.chapterLabel, '第 2 章 / 场景 01');
    workspace.updateCurrentSceneLocation(
      chapterLabel: '第 2 章',
      volumeTitle: '第3卷 七号坏批',
    );
    expect(workspace.currentScene.volumeTitle, '第三卷 七号坏批');
    expect(workspace.availableVolumeTitles, ['第三卷 七号坏批']);

    workspace.createProject(projectName: '细纲卷名归一');
    _addOutline(
      workspace,
      title: '第5章 大纲',
      body: '大纲内容。',
      groupPath: '第三卷 七号坏批',
    );
    workspace.createScene('第5章 大纲', volumeTitle: '第3卷 七号坏批');
    expect(workspace.currentScene.volumeTitle, '第三卷 七号坏批');
    expect(workspace.availableVolumeTitles, ['第三卷 七号坏批']);
  });

  test(
    'workbench outline resolution does not use title fallback when unpinned',
    () {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '细纲显示');
      final outline = _addOutline(
        workspace,
        title: '第7章 独行',
        body: '独行内容。',
        groupPath: '第一卷 海港',
      );

      workspace.createScene('第7章 独行', matchOutline: false);
      final unassociated = workspace.currentScene;
      expect(
        workspace.matchOutlineCandidatesForTitle('第7章 独行').single.nodeId,
        outline.id,
      );
      expect(
        detailedOutlineNodeForScene(
          scene: unassociated,
          worldNodes: workspace.worldNodes,
          pinnedNodeId: workspace.pinnedOutlineNodeIdForScene(unassociated.id),
        ),
        isNull,
      );

      workspace.createScene('第7章 独行');
      final associated = workspace.currentScene;
      expect(workspace.pinnedOutlineNodeIdForScene(associated.id), outline.id);
      workspace.setPinnedOutlineNodeId(sceneId: associated.id, nodeId: null);
      expect(workspace.pinnedOutlineNodeIdForScene(associated.id), isNull);
      expect(
        detailedOutlineNodeForScene(
          scene: associated,
          worldNodes: workspace.worldNodes,
          pinnedNodeId: workspace.pinnedOutlineNodeIdForScene(associated.id),
        )?.id,
        outline.id,
      );
    },
  );
}

WorldNodeRecord _addOutline(
  AppWorkspaceStore workspace, {
  required String title,
  required String body,
  required String groupPath,
}) {
  final created = workspace.createWorldNode()!;
  workspace.updateWorldNode(
    nodeId: created.id,
    title: title,
    type: '细纲',
    summary: groupPath.isEmpty ? body : '$body\n\n- 分组：$groupPath',
  );
  return workspace.worldNodes.singleWhere((node) => node.id == created.id);
}

WorldNodeRecord _nodeById(AppWorkspaceStore workspace, String id) =>
    workspace.worldNodes.singleWhere((node) => node.id == id);
