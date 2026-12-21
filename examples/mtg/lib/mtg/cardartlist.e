// The pictures of the Card Art check list's two rows: a folder for a local path, the MTG Studio logo for the download (v3's own, ilDecker 149 and 188).

use e.mem
use e.ui.control
use e.ui.widget
use e.ui.wintile
use mtg.delphiimg

fn picture(a: *mem.Arena, id: usize) -> (widget.Node, err) {
    var px = delphiimg.img(id)
    let (tile, tile_error) = wintile.tile_node(a, delphiimg.img_w(id), delphiimg.img_h(id), px[0usize..delphiimg.img_w(id) * delphiimg.img_h(id)])
    ret (tile, tile_error)
}

fn pictures(a: *mem.Arena) -> ([]const widget.Node, err) {
    let (made, made_error) = mem.alloc[widget.Node](a, 2usize)
    if made_error != ok { ret (zero, control.TooLarge) }
    let (folder, folder_error) = picture(a, delphiimg.card_art_folder())
    if folder_error != ok { ret (zero, folder_error) }
    let (download, download_error) = picture(a, delphiimg.card_art_download())
    if download_error != ok { ret (zero, download_error) }
    made[0usize] = folder
    made[1usize] = download
    ret (made[0usize..2usize], ok)
}
