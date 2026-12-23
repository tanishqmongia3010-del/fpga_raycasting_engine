set repo_root [file normalize [file join [file dirname [info script]] ..]]
set build_dir [file join $repo_root build]

create_project fpga_raycasting_engine $build_dir -part xc7a100tcsg324-1 -force

add_files -fileset sources_1 [glob -directory [file join $repo_root rtl] *.v]
foreach name {maze cam_x_lut dir_x_lut dir_y_lut plane_x_lut plane_y_lut recip_lut enemy_sprite gun_sprite} {
    add_files -fileset sources_1 [file join $repo_root mem ${name}.mem]
}
add_files -fileset constrs_1 [file join $repo_root constraints nexys_a7.xdc]
set_property top raycaster_top [get_filesets sources_1]

add_files -fileset sim_1 [glob -directory [file join $repo_root sim] *.v]
foreach name {poses expected recip_test} {
    add_files -fileset sim_1 [file join $repo_root mem ${name}.mem]
}
set_property top tb_raycaster_engine [get_filesets sim_1]

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
