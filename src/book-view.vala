/*
 * Copyright (C) 2009-2015 Canonical Ltd.
 * Author: Robert Ancell <robert.ancell@canonical.com>
 *
 * This program is free software: you can redistribute it and/or modify it under
 * the terms of the GNU General Public License as published by the Free Software
 * Foundation, either version 3 of the License, or (at your option) any later
 * version. See http://www.gnu.org/copyleft/gpl.html the full text of the
 * license.
 */



/*
 * GTK4 emphasizes composition over subclassing.
 * BookView basically is the interface (leaky, could be separated into boook/page management which belongs to book,
 * and render-relevant which can stay) and the composition object.
 * scrolling happens from the scenegraph point-of-view below, in the scrolled_window and its child, the drawing_area
 * to avoid over-complication drawing_area is subclassed to implemet measure().
 * updates to drawing_Area should only be necessary if a page changes, scrolling is the responsibility of scrolledwindow,
 * which baiscally moves the (limited) viewport across the (unimited) canvas
 */
public class BookView : Gtk.Box {
    /* Book being rendered */
    public Book book { get; private set; }
    // private HashTable<Page, PageView> page_data;

    /* True if the view needs to be laid out again */
    private bool need_layout;
    private bool laying_out;

    /* Currently selected page */
    private PageView? selected_page_view = null;
    public Page? selected_page
    {
        get {
            if (selected_page_view != null)
                return selected_page_view.page;
            else
                return null;
        }
        set {
            if (selected_page == value)
                return;

            if (value != null)
                select_page_view (value.get_page_view ()); // page_data.lookup (value));
            else
                select_page_view (null);
        }
    }

    /* Widget being rendered to */
    private Gtk.ScrolledWindow scrolled_window;
    private Canvas drawing_area;

    private new string cursor;

    private Gtk.EventControllerMotion motion_controller;
    private Gtk.EventControllerScroll cursor_scroll_controller;
    private Gtk.EventControllerKey key_controller;
    private Gtk.GestureClick primary_click_gesture;
    private Gtk.GestureClick secondary_click_gesture;
    private Gtk.EventControllerFocus focus_controller;


    public signal void page_selected (Page? page);
    public signal void show_page (Page page);
    public signal void show_menu (Gtk.Widget from, double x, double y);

    public BookView (Book book) {
        GLib.Object (orientation : Gtk.Orientation.VERTICAL);
        this.book = book;

        /* Load existing pages */
        for (var i = 0; i < book.n_pages; i++) {
            Page page = book.get_page (i);
            add_cb (book, page);
        }

        selected_page = book.get_page (0);

        /* Watch for new pages */
        book.page_added.connect (add_cb);
        book.page_removed.connect (remove_cb);
        book.reordered.connect (reorder_cb);
        book.cleared.connect (clear_cb);

        need_layout = true;
        cursor = "arrow";

        drawing_area = new Canvas (book, this);
        drawing_area.set_size_request (200, 100);
        drawing_area.can_focus = true;
        drawing_area.focusable = true;
        drawing_area.vexpand = true;

        // Use GtkScrolledWindow for automatic scrollbar management
        scrolled_window = new Gtk.ScrolledWindow ();
        scrolled_window.set_policy (Gtk.PolicyType.ALWAYS, Gtk.PolicyType.NEVER); // Horizontal only
        scrolled_window.hexpand = true;
        scrolled_window.vexpand = true;

        scrolled_window.set_propagate_natural_width (true);
        scrolled_window.set_propagate_natural_height (true);
        scrolled_window.set_overlay_scrolling (false);
        scrolled_window.set_child (drawing_area);


        append (scrolled_window);

        drawing_area.resize.connect (drawing_area_resize_cb);


        motion_controller = new Gtk.EventControllerMotion ();
        motion_controller.motion.connect (motion_cb);
        drawing_area.add_controller (motion_controller);

        cursor_scroll_controller = new Gtk.EventControllerScroll (
                                                                  Gtk.EventControllerScrollFlags.BOTH_AXES
                                                                  | Gtk.EventControllerScrollFlags.DISCRETE
        );
        cursor_scroll_controller.scroll.connect (cursor_scroll_cb);
        drawing_area.add_controller (cursor_scroll_controller);

        key_controller = new Gtk.EventControllerKey ();
        key_controller.key_pressed.connect (key_cb);

        scrolled_window.add_controller (key_controller);
        scrolled_window.grab_focus ();

        primary_click_gesture = new Gtk.GestureClick ();
        primary_click_gesture.button = Gdk.BUTTON_PRIMARY;
        primary_click_gesture.pressed.connect (primary_pressed_cb);
        primary_click_gesture.released.connect (primary_released_cb);
        drawing_area.add_controller (primary_click_gesture);

        secondary_click_gesture = new Gtk.GestureClick ();
        secondary_click_gesture.button = Gdk.BUTTON_SECONDARY;
        secondary_click_gesture.pressed.connect (secondary_pressed_cb);
        secondary_click_gesture.released.connect (secondary_released_cb);
        drawing_area.add_controller (secondary_click_gesture);

        focus_controller = new Gtk.EventControllerFocus ();
        focus_controller.enter.connect_after (focus_cb);
        focus_controller.leave.connect_after (focus_cb);
        drawing_area.add_controller (focus_controller);

        drawing_area.visible = true;
    }

    ~BookView () {
        book.page_added.disconnect (add_cb);
        book.page_removed.disconnect (remove_cb);
        book.reordered.disconnect (reorder_cb);
        book.cleared.disconnect (clear_cb);
        drawing_area.resize.disconnect (drawing_area_resize_cb);
        motion_controller.motion.disconnect (motion_cb);
        cursor_scroll_controller.scroll.disconnect (cursor_scroll_cb);
        key_controller.key_pressed.disconnect (key_cb);
        primary_click_gesture.pressed.disconnect (primary_pressed_cb);
        primary_click_gesture.released.disconnect (primary_released_cb);
        secondary_click_gesture.pressed.disconnect (secondary_pressed_cb);
        secondary_click_gesture.released.disconnect (secondary_released_cb);
        focus_controller.enter.disconnect (focus_cb);
        focus_controller.leave.disconnect (focus_cb);
    }

    private PageView get_nth_page (int n) {
        Page page = book.get_page (n);
        return page.get_page_view ();
    }

    private PageView get_next_page (PageView page) {
        for (var i = 0; ; i++) {
            var p = book.get_page (i);
            if (p == null)
                break;
            if (p == page.page) {
                p = book.get_page (i + 1);
                if (p != null)
                    return p.get_page_view ();
            }
        }

        return page;
    }

    private PageView get_prev_page (PageView page_view) {
        var prev_page = page_view;
        for (var i = 0; ; i++) {
            var p = book.get_page (i);
            if (p == null)
                break;
            if (p == page_view.page)
                return prev_page;
            prev_page = p.get_page_view ();
        }

        return page_view;
    }

    private void page_view_changed_cb (PageView page) {
        redraw ();
    }

    private void page_view_size_changed_cb (PageView page) {
        need_layout = true;
        redraw ();
    }

    private void add_cb (Book book, Page page) {
        var page_view = page.get_page_view ();
        page_view.changed.connect (page_view_changed_cb);
        page_view.size_changed.connect (page_view_size_changed_cb);
        need_layout = true;
        redraw ();
    }

    private void set_selected_page_view (PageView? page) {
        /* Deselect existing page if changed */
        if (selected_page_view != null && page != selected_page_view)
            selected_page_view.selected = true;

        selected_page_view = page;
        redraw ();
        if (selected_page_view == null)
            return;

        /* Select new page if widget has focus */
        if (!drawing_area.has_focus)
            selected_page_view.selected = false;
        else
            selected_page_view.selected = true;
    }

    private void show_page_view (PageView? page) {
        if (page == null)
            return;

        var left_edge = page.x_offset;
        /*visual effect: center page if possible*/
        int width = scrolled_window.get_width ();
        double empty = width - page.width;
        double pos = left_edge - empty / 2;

        scroll_to (pos);
    }

    private void scroll_to (double x) {
        Gtk.Adjustment hadj = scrolled_window.get_hadjustment ();
        hadj.set_value (x);
        scrolled_window.set_hadjustment (hadj);
    }

    private void select_page_view (PageView? page_view) {
        if (selected_page_view == page_view)
            return;

        set_selected_page_view (page_view);
        show_page_view (page_view);

        if (page_view != null) {
            Page p = page_view.page;
            page_selected (p);
        }
    }

    private void select_page_view_without_show (PageView? page_view) {
        if (selected_page_view == page_view)
            return;

        set_selected_page_view (page_view);

        if (page_view != null) {
            Page p = page_view.page;
            page_selected (p);
        }
    }

    private void remove_cb (Book book, Page page) {
        PageView new_selection = selected_page_view;

        /* Select previous page or next if removing the selected page */
        if (page == selected_page) {
            new_selection = get_prev_page (selected_page_view);
            if (new_selection == selected_page_view)
                new_selection = get_next_page (selected_page_view);
            selected_page_view = null;
        }
        var page_view = page.get_page_view ();
        page_view.changed.disconnect (page_view_changed_cb);
        page_view.size_changed.disconnect (page_view_size_changed_cb);

        select_page_view (new_selection);

        need_layout = true;
        redraw ();
    }

    private void reorder_cb (Book book) {
        need_layout = true;
        redraw ();
    }

    private void clear_cb (Book book) {
        selected_page_view = null;
        page_selected (null);
        need_layout = true;
        redraw ();
    }

    public void drawing_area_resize_cb (int width, int height) {
        need_layout = true;
    }

    private PageView ? get_page_at (int x, int y, out int x_, out int y_) {
        x_ = y_ = 0;
        for (var i = 0; i < book.n_pages; i++) {
            var page = get_nth_page (i);
            var left = page.x_offset;
            var right = left + page.width;
            var top = page.y_offset;
            var bottom = top + page.height;
            if (x >= left && x <= right && y >= top && y <= bottom) {
                x_ = x - left;
                y_ = y - top;
                return page;
            }
        }

        return null;
    }

    private void primary_pressed_cb (Gtk.GestureClick controler, int n_press, double x, double y) {
        button_cb (controler, Gdk.BUTTON_PRIMARY, true, n_press, x, y);
    }

    private void primary_released_cb (Gtk.GestureClick controler, int n_press, double x, double y) {
        button_cb (controler, Gdk.BUTTON_PRIMARY, false, n_press, x, y);
    }

    private void secondary_pressed_cb (Gtk.GestureClick controler, int n_press, double x, double y) {
        button_cb (controler, Gdk.BUTTON_SECONDARY, true, n_press, x, y);
    }

    private void secondary_released_cb (Gtk.GestureClick controler, int n_press, double x, double y) {
        button_cb (controler, Gdk.BUTTON_SECONDARY, false, n_press, x, y);
    }

    private void button_cb (Gtk.GestureClick controler, int button, bool press, int n_press, double dx, double dy) {
        scrolled_window.grab_focus ();
        int x = 0, y = 0;
        PageView clicked_page = get_page_at ((int) ((int) dx), (int) dy, out x, out y);
        //fix drag&drop: page select only on button_up
        if (!press && button == Gdk.BUTTON_PRIMARY)
            select_page_view (clicked_page);
        if (press && button == Gdk.BUTTON_SECONDARY)
            select_page_view_without_show  (clicked_page);

        if (selected_page_view == null || selected_page_view != clicked_page)
            return;

        /* Modify page */
        if (button == Gdk.BUTTON_PRIMARY) {
            if (press)
                selected_page_view.button_press (x, y);
            else if (press && n_press == 2)
                show_page (selected_page);
            else if (!press)
                selected_page_view.button_release (x, y);
        }

        /* Show pop-up menu on right click */
        if (button == Gdk.BUTTON_SECONDARY)
            show_menu (drawing_area, dx, dy);
    }

    private new void set_cursor (string cursor) {
        if (this.cursor == cursor)
            return;
        this.cursor = cursor;

        Gdk.Cursor c = new Gdk.Cursor.from_name (cursor, null);
        drawing_area.set_cursor (c);
    }

    private void motion_cb (Gtk.EventControllerMotion controler, double dx, double dy) {
        string cursor = "arrow";

        int event_x = (int) dx;
        int event_y = (int) dy;

        var event_state = controler.get_current_event_state ();

        /* Dragging */
        if (selected_page_view != null && (event_state & Gdk.ModifierType.BUTTON1_MASK) != 0) {
            var x = (int) (event_x - selected_page_view.x_offset);
            var y = (int) (event_y - selected_page_view.y_offset);
            selected_page_view.motion (x, y);
            cursor = selected_page_view.cursor;
        } else {
            int x, y;
            var over_page = get_page_at ((int) (event_x), (int) event_y, out x, out y);
            if (over_page != null) {
                over_page.motion (x, y);
                cursor = over_page.cursor;
            }
        }

        set_cursor (cursor);
    }

    private bool key_cb (Gtk.EventControllerKey controler, uint keyval, uint keycode, Gdk.ModifierType state) {
        switch (keyval) {
        case Gdk.Key.Home :
            selected_page = book.get_page (0);
            return true;
        case Gdk.Key.Left :
            select_page_view (get_prev_page (selected_page_view));
            return true;
        case Gdk.Key.Right :
            select_page_view (get_next_page (selected_page_view));
            return true;
        case Gdk.Key.End :
            selected_page = book.get_page ((int) book.n_pages - 1);
            return true;

            default :
            return false;
        }
    }

    private void focus_cb (Gtk.EventControllerFocus controler) {
        set_selected_page_view (selected_page_view);
    }

    private bool cursor_scroll_cb (Gtk.EventControllerScroll controller, double dx, double dy) {
        if (dx == 0 && dy == 0) {
            return false;
        } else if (dy >= 0 && dx >= 0) {
            // Down and/or right
            select_next_page ();
        } else if (dy <= 0 && dx <= 0) {
            // Up and/or left
            select_prev_page ();
        }
        return true;
    }

    public void redraw () {
        drawing_area.queue_draw ();
    }

    public void select_next_page () {
        select_page_view (get_next_page (selected_page_view));
    }

    public void select_prev_page () {
        select_page_view (get_prev_page (selected_page_view));
    }
}
