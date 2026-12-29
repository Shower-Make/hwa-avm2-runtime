package display;

/**
 * 角色动画空间在完成子件烘焙（bakeAnimation）与碰撞盒提取（extractHitboxes）后的
 * 可选内存瘦身接口：释放已不再参与运行时渲染的未烘焙时间轴 AST 与原始大文本缓存，
 * 大幅降低 HashLink 存活堆基数（pages_total_memory），缩短并减少 major GC。
 */
interface ICompactableAnimSpace extends IAnimSpace {
	function compactAfterBake():Void;
}
