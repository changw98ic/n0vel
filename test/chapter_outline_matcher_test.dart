import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/domain/chapter_outline_matcher.dart';
import 'package:novel_writer/domain/workspace_models.dart';

void main() {
  group('chapter outline matching', () {
    test('matches normalized titles and chapter number variants', () {
      const nodes = [
        WorldNodeRecord(
          id: 'outline-3',
          title: '第3章 · 归航',
          type: '细纲',
          summary: '- 分组：第二卷\n归航当天，主角回到旧港。\n- 分组说明：终局卷',
        ),
        WorldNodeRecord(
          id: 'outline-4',
          title: 'Chapter 4 - 灯塔',
          type: '细纲',
          summary: '灯塔在夜雾中亮起。',
        ),
      ];

      expect(
        matchDetailedOutlineTitle(title: '第三章 归航', worldNodes: nodes)?.nodeId,
        'outline-3',
      );
      expect(
        matchDetailedOutlineTitle(title: '第 3 章', worldNodes: nodes)?.nodeId,
        'outline-3',
      );
      expect(
        matchDetailedOutlineTitle(
          title: 'chapter 4：灯塔',
          worldNodes: nodes,
        )?.nodeId,
        'outline-4',
      );
      expect(
        matchDetailedOutlineTitle(title: '归航', worldNodes: nodes)?.nodeId,
        'outline-3',
      );
    });

    test('strips grouping metadata from the matched outline body', () {
      const node = WorldNodeRecord(
        id: 'outline-3',
        title: '第 3 章 归航',
        type: '细纲',
        summary: '- 分组：第二卷\n\n归航当天，主角回到旧港。\n\n- 分组说明：终局卷\n补充说明不应进入正文。',
      );
      expect(detailedOutlineBody(node), '归航当天，主角回到旧港。');
      expect(
        detailedOutlineBody(
          const WorldNodeRecord(
            id: 'outline-empty',
            title: '第 9 章 空章',
            type: '细纲',
            summary: '- 分组：第二卷\n- 分组说明：只有说明',
            detail: '细纲详情。',
          ),
        ),
        '细纲详情。',
      );
      expect(
        detailedOutlineBody(
          const WorldNodeRecord(
            id: 'outline-rule',
            title: '第 10 章 规则',
            type: '细纲',
            summary: '- 分组说明：只有说明',
            ruleSummary: '规则摘要。',
          ),
        ),
        '规则摘要。',
      );
      expect(
        detailedOutlineBody(
          const WorldNodeRecord(
            id: 'outline-empty',
            title: '第 11 章',
            type: '细纲',
            summary: '- 分组：第二卷\n- 分组说明：只有说明',
          ),
        ),
        isEmpty,
      );
    });

    test('returns null for ambiguous or non-outline nodes', () {
      const nodes = [
        WorldNodeRecord(id: 'a', title: '第 1 章 归航', type: '细纲', summary: '甲'),
        WorldNodeRecord(id: 'b', title: '第1章，归航', type: '细纲', summary: '乙'),
        WorldNodeRecord(id: 'c', title: '第 2 章 启程', type: '世界观', summary: '丙'),
      ];
      expect(
        matchDetailedOutlineTitle(title: '第一章 归航', worldNodes: nodes),
        isNull,
      );
      expect(
        matchDetailedOutlineTitle(title: '第一章 启程', worldNodes: nodes),
        isNull,
      );
      expect(
        matchDetailedOutlineTitle(
          title: '第一章 归航',
          worldNodes: const [
            WorldNodeRecord(
              id: 'a',
              title: '第 1 章 归航',
              type: '细纲',
              summary: '甲',
            ),
            WorldNodeRecord(id: 'b', title: '第一章 归航', type: '细纲', summary: '乙'),
          ],
        )?.nodeId,
        'b',
      );
      expect(
        matchDetailedOutlineTitle(title: '   ', worldNodes: nodes),
        isNull,
      );
    });

    test('scene lookup prefers pinned node then linked node', () {
      const scene = SceneRecord(
        id: 'scene-1',
        chapterLabel: '第 1 章 / 场景 01',
        title: '第一章 启程',
      );
      const nodes = [
        WorldNodeRecord(
          id: 'pinned',
          title: '第 8 章 旧稿',
          type: '细纲',
          summary: '固定内容',
          linkedSceneIds: [],
        ),
        WorldNodeRecord(
          id: 'linked',
          title: '第 9 章 关联稿',
          type: '细纲',
          summary: '关联内容',
          linkedSceneIds: ['scene-1'],
        ),
        WorldNodeRecord(
          id: 'matched',
          title: '第 1 章 启程',
          type: '细纲',
          summary: '匹配内容',
        ),
      ];
      expect(
        detailedOutlineNodeForScene(
          scene: scene,
          worldNodes: nodes,
          pinnedNodeId: 'pinned',
        )?.id,
        'pinned',
      );
      expect(
        detailedOutlineNodeForScene(
          scene: scene,
          worldNodes: nodes,
          pinnedNodeId: null,
        )?.id,
        'linked',
      );
      expect(
        detailedOutlineNodeForScene(
          scene: scene,
          worldNodes: const [
            WorldNodeRecord(
              id: 'matched',
              title: '第 1 章 启程',
              type: '细纲',
              summary: '匹配内容',
            ),
          ],
          pinnedNodeId: null,
        ),
        isNull,
      );
      expect(
        detailedOutlineNodeForScene(
          scene: scene,
          worldNodes: const [],
          pinnedNodeId: null,
        ),
        isNull,
      );
    });
  });
}
