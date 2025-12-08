public class Canvas : Gtk.DrawingArea {
    private Book book;
    private BookView book_view;

    private int book_width=0;
    private int book_height=0;
    public Canvas(Book book, BookView book_view) {
        this.set_draw_func(draw_cb);
        this.book = book;
        this.book_view = book_view;
    }

    public override Gtk.SizeRequestMode get_request_mode() {
        return Gtk.SizeRequestMode.WIDTH_FOR_HEIGHT;
    }

    public override void measure(Gtk.Orientation orientation, int for_size, out int minimum, out int natural, out int minimum_baseline, out int natural_baseline) {
        if (orientation == Gtk.Orientation.HORIZONTAL) {
            layout_into (0, for_size, out book_width, out book_height);
            minimum = book_width;
        }
        if (orientation == Gtk.Orientation.VERTICAL) {
        layout_into (book_width,for_size, out book_width, out book_height);
        minimum = book_height;
        }
        natural = minimum;
        minimum_baseline = -1;
        natural_baseline = -1;
    }

    public void draw_cb (Gtk.DrawingArea drawing_area, Cairo.Context context, int width, int height)
    {
        //Todo: reduce calls to layout & redraws
        debug("draw_cb: width:%i, height:%i\n",width,height);
        layout ();

        double left, top, right, bottom;
        context.clip_extents (out left, out top, out right, out bottom);

        var ruler_color = get_style_context ().get_color ();
        Gdk.RGBA ruler_color_selected = {};
        ruler_color_selected.parse("#3584e4");  /* Gnome Blue 3 */

        /* Render each page */
        for (var i = 0; i < book.n_pages; i++)
        {
            PageView page = book.get_page (i).get_page_view ();
            var left_edge = page.x_offset;
            var right_edge = page.x_offset + page.width;

            /* Page not visible, don't render */
            if (right_edge < left || left_edge > right)
                continue;

            context.save ();
            page.render (context, page == book_view.selected_page.get_page_view () ? ruler_color_selected : ruler_color);
            context.restore ();

            if (page.selected)
                drawing_area.get_style_context ().render_focus (context,
                                                                page.x_offset,
                                                                page.y_offset,
                                                                page.width,
                                                                page.height);
        }
    }

    private bool laying_out=false;
    private void layout ()
    {
        //Todo: reduce calls to layout & redraws
        debug("start layout");

        laying_out = true;

        int width = get_width();
        int height = this.get_height();

        layout_into (width, height, out book_width, out book_height);
        debug("render width:%i, height:%i\n",book_width,book_height);

        set_size_request(book_width, -1);
        laying_out = false;
    }

    private void layout_into (int width, int height, out int book_width, out int book_height)
    {
        /* Get maximum page resolution */
        int max_dpi = 0;
        for (var i = 0; i < book.n_pages; i++)
        {
            PageView page = book.get_page (i).get_page_view ();
            var p = page.page;
            if (p.dpi > max_dpi)
                max_dpi = p.dpi;
        }

        /* Get area required to fit all pages */
        int max_width = 0, max_height = 0;
        for (var i = 0; i < book.n_pages; i++)
        {
            PageView page = book.get_page (i).get_page_view ();
            var p = page.page;
            var w = p.width;
            var h = p.height;

            /* Scale to the same DPI */
            w = (int) ((double)w * max_dpi / p.dpi + 0.5);
            h = (int) ((double)h * max_dpi / p.dpi + 0.5);

            if (w > max_width)
                max_width = w;
            if (h > max_height)
                max_height = h;
        }

        var aspect = (double)width / height;
        var max_aspect = (double)max_width / max_height;

        /* Get total dimensions of all pages */
        book_width = 0;
        book_height = 0;
         for (var i = 0; i < book.n_pages; i++)
        {
            PageView page = book.get_page (i).get_page_view ();
            var p = page.page;

            /* NOTE: Using double to avoid overflow for large images */
            if (max_aspect > aspect)
            {
                /* Set width scaled on DPI and maximum width */
                int w = (int) ((double)p.width * max_dpi * width / (p.dpi * max_width));
                page.width = w;
            }
            else
            {
                /* Set height scaled on DPI and maximum height */
                int h = (int) ((double)p.height * max_dpi * height / (p.dpi * max_height));
                page.height = h;
            }

            var h = page.height;
            if (h > book_height)
                book_height = h;
            book_width += page.width + page.spacing;
        }
        //  if (pages != null)
        //      book_width -= spacing;

        int x_offset_local = 0;
        for (var i = 0; i < book.n_pages; i++)
        {
            PageView page = book.get_page (i).get_page_view ();
            /* Layout pages left to right */
            page.x_offset = x_offset_local;
            x_offset_local += page.width + page.spacing;

            /* Centre page vertically */
            page.y_offset = (height - page.height) / 2;
        }
    }


}
