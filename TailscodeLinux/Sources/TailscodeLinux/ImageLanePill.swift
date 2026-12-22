import CGtkShim
import TailscodeCore

/// The composer's way in to pictures, wearing where they are: the one control that is always on
/// screen answers whether the machine is working, how far it has got and whether something landed,
/// so nobody has to keep the Studio open to know.
struct ImageLanePill {
    let button: UnsafeMutablePointer<GtkWidget>
    let ring: ForgeButtonRing
    /// What the pill promises while nothing is out.
    let line: String

    func wear(_ light: ForgeLight, out: Int) {
        let spoken = ImageGenEntryPoint.spoken(light, out: out)
        ring.apply(light)
        Tip.set(button, spoken ?? line)
        tailscode_set_accessible_label(button, spoken ?? ImageGenEntryPoint.title)
    }
}
