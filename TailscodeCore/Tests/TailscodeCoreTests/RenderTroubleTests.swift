import Testing

@testable import TailscodeCore

@Suite("What a render that broke is said to have died of")
struct RenderTroubleTests {
    @Test("A full card is said plainly, however torch puts it and whatever ComfyUI hangs under it")
    func memory() {
        let tips = "\nThis error means you ran out of memory on your GPU.\n\nTIPS: you might have set the batch_size to a large number."
        let plain = "The graphics card ran out of memory. Close what else is using it, or pick a smaller size."
        for (message, kind) in [
            ("Allocation on device 0 would exceed allowed memory." + tips, "torch.OutOfMemoryError"),
            ("Allocation on device", "torch.OutOfMemoryError"),
            ("CUDA out of memory. Tried to allocate 2.00 GiB. GPU 0 has a total capacity of 23.99 GiB.\n", "torch.cuda.OutOfMemoryError"),
            ("CUDA error: out of memory", "torch.AcceleratorError"),
        ] {
            #expect(
                RenderTrouble.words(["exception_message": message, "exception_type": kind, "node_type": "KSampler"])
                    == plain)
        }
    }

    @Test("A full disk and half a model file each say what to do about it")
    func disk() {
        #expect(
            RenderTrouble.words([
                "exception_message": "[Errno 28] No space left on device: '/out/a_00001_.png'\n",
                "exception_type": "OSError", "node_type": "SaveImage",
            ]) == "The machine's disk is full. Make room on it, then try again.")
        #expect(
            RenderTrouble.words([
                "exception_message": "Error while deserializing header: MetadataIncompleteBuffer\n",
                "exception_type": "safetensors_rust.SafetensorError", "node_type": "UNETLoader",
            ]) == "A model file on the machine is damaged or only partly downloaded. Download it again.")
    }

    @Test("Anything else keeps the machine's own words, down to their first line")
    func own() {
        #expect(
            RenderTrouble.words([
                "exception_message": "\nmat1 and mat2 shapes cannot be multiplied\n\nTIPS: If you have any \"Load CLIP\" nodes in your workflow",
                "exception_type": "RuntimeError", "node_type": "KSampler",
            ]) == "KSampler failed: mat1 and mat2 shapes cannot be multiplied")
        #expect(RenderTrouble.words(["exception_message": "", "exception_type": "KeyError", "node_id": "7"]) == "7 failed: KeyError")
        #expect(RenderTrouble.words(["exception_message": "no such file"]) == "no such file")
        #expect(RenderTrouble.words([:]) == "The render failed and said nothing about why")
        #expect(RenderTrouble.words(["exception_message": " \n "]) == "The render failed and said nothing about why")
    }
}
