extends SceneTree
## C4: locomotion-to-skill direction, confirmed hit sounds, and original headshot damage range.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(('PASS ' if ok else 'FAIL ')+message)
	if not ok: failures += 1
func _init() -> void:
	await process_frame
	seed(6400)
	TranslationServer.set_locale('ar'); root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game=root.get_node('Game')
	var state=load('res://tools/test_state.gd').new(self)
	state.reset_fixture()
	game.settings.map='Map012_Net'; game.settings.bots_per_team=1; game.settings.kill_limit=999
	change_scene_to_file('res://game/match.tscn'); await scene_changed
	for i in 15: await physics_frame
	var m=current_scene
	for a in get_nodes_in_group('actors'):
		a.get_node('Controller').set_physics_process(false)
		a.set_physics_process(false)
		a.invuln=0.0
	var p=m.player
	var r=p.rig
	r.play('run',false,false,true)
	check(r.active_node('lower').play_mode==AnimationNodeAnimation.PLAY_MODE_BACKWARD,'backward locomotion reverses the run cycle')
	for clip in ['Spin01_Knife','JumpStar01_Protoss','Halloween012_Skill02']:
		r.play('run',false,false,true)
		r.play_special(clip)
		r.play('run',false,false,true)
		check(r.active_node('lower').play_mode==AnimationNodeAnimation.PLAY_MODE_FORWARD,clip+' plays forward after backward locomotion')
		check(r.current_clip('lower').begins_with(clip),'the original skill clip is selected')
		r.stop_special()
	r.play('run',true,false,false)
	check(r.current_clip('lower').begins_with('Run01'),'moving and firing retains the original lower-body run clip')
	check(r.current_clip('upper').begins_with('Fire01'),'moving and firing preserves the split upper-body fire clip')
	r.play('run',false,true,false)
	check(r.current_clip('upper').begins_with('Reload01'),'reload preserves the upper-body reload clip')
	r.play('idle')
	check(r.current_clip('lower').begins_with('Idle01'),'stopping returns to idle')
	var e=get_nodes_in_group('actors').filter(func(a):return a.team!=p.team)[0]
	e.max_hp=10000; e.hp=10000
	for sample in [{'shield':100.0,'head':false,'family':'imp_amour'},{'shield':0.0,'head':true,'family':'imp_bullet_body'},{'shield':5.0,'head':true,'family':'imp_amour'}]:
		e.shield=sample.shield
		var old=m.hud.get_children()
		e.take_damage(10.0,p,sample.head,'weapon_001')
		var sounds=m.hud.get_children().filter(func(n):return n is AudioStreamPlayer and n not in old)
		check(sounds.size()==1 and sounds[0].stream.resource_path.get_file().begins_with(sample.family),'confirmed '+('head' if sample.head else 'body')+' hit with shield %.0f uses %s' %[sample.shield,sample.family])
	var old=m.hud.get_children()
	e.invuln=2.0; e.take_damage(10.0,p,false,'weapon_001')
	check(not m.hud.get_children().any(func(n):return n is AudioStreamPlayer and n not in old),'invulnerability emits no confirmed impact sound')
	e.invuln=0.0; e.shield=0.0
	var w=p.weapon
	var dealt=[]
	e.damaged.connect(func(amount,_who,head):dealt.append([amount,head]))
	for i in 30:
		w._apply_hit({'collider':e,'head':true,'position':e.global_position+Vector3.UP*1.2,'normal':Vector3.FORWARD},100.0)
	check(dealt.size()==30 and dealt.all(func(h):return h[1] and h[0]>=125.0-0.01 and h[0]<=175.0+0.01),'real headshot hits use original 1.25–1.75 multiplier')
	w._apply_hit({'collider':e,'head':false,'position':e.global_position+Vector3.UP*0.8,'normal':Vector3.FORWARD},100.0)
	check(not dealt[-1][1] and is_equal_approx(dealt[-1][0],100.0),'a processed body hit keeps ordinary damage')
	var before_revive=m.get_children()
	p.alive=false
	p.spawn_at(p.global_transform)
	var reborn=m.get_children().filter(func(n):return n is AudioStreamPlayer3D and n not in before_revive and n.stream.resource_path.get_file().begins_with('UI_reborn'))
	check(reborn.size()==1,'revival plays the original UI_reborn cue once')
	check(p.alive and p.hp==p.max_hp and p.shield==p.max_shield and p.invuln==2.0,'revival preserves existing HP, shield and protection')
	var args=OS.get_cmdline_user_args()
	if DisplayServer.get_name()!='headless' and not args.is_empty() and args[-1].ends_with('/'):
		DirAccess.make_dir_recursive_absolute(args[-1])
		r.play_special('Spin01_Knife'); r.play('run',false,false,true)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[-1].path_join('skill_after_backwards.png'))
	m.over=true;current_scene=null;m.queue_free()
	for i in 15: await process_frame
	state.restore()
	print('GAME FEEL: %s (%d failures)'%['PASS' if failures==0 else 'FAIL',failures])
	quit(1 if failures else 0)
