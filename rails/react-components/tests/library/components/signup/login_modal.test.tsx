import React from "react";
import { act, fireEvent, render, screen } from "@testing-library/react";
import LoginModal from "../../../../src/library/components/signup/login_modal";
import { mockJquery } from "../../helpers/mock-jquery";

const post = jest.fn(() => ({ done: () => ({ fail: jest.fn() }) }));
mockJquery({ post });

describe("When I try to render signup user type selector", () => {
  beforeEach(() => {
    post.mockClear();
  });

  it("should render", () => {
    render(<LoginModal />);

    // Check for the presence of various elements in the modal
    expect(screen.getByText("Log In")).toBeInTheDocument();
    expect(screen.getByText("Sign in with:")).toBeInTheDocument();
    expect(screen.getByText("Or")).toBeInTheDocument();
    expect(screen.getByText("Username")).toBeInTheDocument();
    expect(screen.getByText("Password")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Forgot your username or password?" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Log In!" })).toBeInTheDocument();
  });

  it("sends the typed credentials when the form is submitted right after typing", () => {
    const { container } = render(<LoginModal />);
    const login = container.querySelector("input[name='user[login]']") as HTMLInputElement;
    const password = container.querySelector("input[name='user[password]']") as HTMLInputElement;

    // Pressing Enter submits the form right away, without letting any pending timers run.
    fireEvent.change(login, { target: { value: "student" } });
    fireEvent.change(password, { target: { value: "password" } });
    fireEvent.submit(password.form as HTMLFormElement);

    expect(post).toHaveBeenCalledTimes(1);
    expect(post).toHaveBeenCalledWith("/api/v1/users/sign_in", {
      user: { login: "student", password: "password" }
    });
  });

  it("sends the corrected password when it is fixed and submitted right away", async () => {
    const { container } = render(<LoginModal />);
    const login = container.querySelector("input[name='user[login]']") as HTMLInputElement;
    const password = container.querySelector("input[name='user[password]']") as HTMLInputElement;

    fireEvent.change(login, { target: { value: "student" } });
    fireEvent.change(password, { target: { value: "Password" } });
    // let any pending updates finish, as after a failed attempt
    await act(async () => { await new Promise(resolve => setTimeout(resolve, 10)); });
    fireEvent.submit(password.form as HTMLFormElement);
    expect(post).toHaveBeenLastCalledWith("/api/v1/users/sign_in", {
      user: { login: "student", password: "Password" }
    });

    fireEvent.change(password, { target: { value: "password" } });
    fireEvent.submit(password.form as HTMLFormElement);
    expect(post).toHaveBeenLastCalledWith("/api/v1/users/sign_in", {
      user: { login: "student", password: "password" }
    });
  });
});
