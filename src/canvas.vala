public class Canvas : Gtk.DrawingArea {

    public Canvas() {
        // Constructor code (if needed) can go here
    }

    // Override the size_request method
    public override Gtk.SizeRequestMode get_request_mode() {
        // Return the desired size request mode
        return Gtk.SizeRequestMode.WIDTH_FOR_HEIGHT; // Example mode
    }

    public override void measure(Gtk.Orientation orientation, int for_size, out int minimum, out int natural, out int minimum_baseline, out int natural_baseline) {
        // Implement your measuring logic here
        // Example: set minimum and natural sizes to a default value
        minimum = 100;
        natural = 200;
        minimum_baseline = -1;
        natural_baseline = -1;
    }
}
